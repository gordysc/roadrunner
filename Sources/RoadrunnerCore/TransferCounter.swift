import Foundation
import Synchronization

/// Counts bytes for every task in a set of `URLSession`s, as they move.
///
/// `URLSession` reports progress to a *delegate*: an object it calls back as
/// data arrives or leaves. Counting there, rather than waiting for each
/// request to finish, is what lets the gauge move smoothly mid-transfer.
/// It also means the downloaded data is never kept: once a chunk is counted,
/// it's thrown away, so a 1 GB test doesn't use 1 GB of memory.
///
/// This is a `class`, not a `struct`, because the delegate must be one shared
/// object that the session and the engine both point at. A struct would be
/// copied, and each copy would count on its own.
///
/// `@unchecked Sendable`: `URLSession` calls the delegate on its own
/// background queue while the engine reads the totals from another thread.
/// Swift can't prove that's safe for an `NSObject` subclass, so we promise it
/// ourselves. The promise holds because every mutable value sits in a `Mutex`.
final class TransferCounter: NSObject, URLSessionDataDelegate, @unchecked Sendable {
    /// Bytes received across all tasks.
    ///
    /// A `Mutex` guards a value so only one thread touches it at a time:
    /// `withLock` hands you the value, and nobody else can get it until you return.
    private let received = Mutex<Int64>(0)

    /// Bytes sent across all tasks.
    private let sent = Mutex<Int64>(0)

    /// A continuation for each running task, keyed by the task object itself.
    ///
    /// A *continuation* is how callback-style code wakes up an `await`. The
    /// engine awaits each request; the delegate resumes it when the request ends.
    ///
    /// `ObjectIdentifier` is a hashable stand-in for "this exact object". The
    /// task's own `taskIdentifier` won't do: this delegate serves several
    /// sessions, and each session numbers its tasks from 1.
    private let waiting = Mutex<[ObjectIdentifier: CheckedContinuation<Void, any Error>]>([:])

    /// The first real (non-cancel) failure, so the engine can stop the test.
    private let failure = Mutex<(any Error)?>(nil)

    /// The running byte total for one direction.
    ///
    /// - Parameter direction: `.download` reads bytes received, `.upload` bytes sent.
    func total(for direction: Direction) -> Int64 {
        switch direction {
        case .download: received.withLock { $0 }
        case .upload: sent.withLock { $0 }
        }
    }

    /// The first error a request hit, other than being cancelled.
    var firstError: (any Error)? {
        failure.withLock { $0 }
    }

    /// Starts a task and waits until it finishes.
    ///
    /// If the awaiting Swift task is cancelled, the `URLSessionTask` is
    /// cancelled too, which makes the delegate resume us with an error.
    ///
    /// - Parameter task: A task from the session this object is the delegate of.
    /// - Throws: The request's error, or `BadStatus` for a non-2xx reply.
    func run(_ task: URLSessionTask) async throws {
        // `withTaskCancellationHandler` runs `onCancel` the moment the Swift
        // task is cancelled, even while we're suspended in the `await` below.
        try await withTaskCancellationHandler {
            try await withCheckedThrowingContinuation { continuation in
                waiting.withLock { $0[ObjectIdentifier(task)] = continuation }
                task.resume()
            }
        } onCancel: {
            task.cancel()
        }
    }

    // MARK: - URLSessionDataDelegate

    /// Called for each chunk a download receives. We count it and drop it.
    func urlSession(_ session: URLSession, dataTask: URLSessionDataTask, didReceive data: Data) {
        received.withLock { $0 += Int64(data.count) }
    }

    /// Called as an upload's body goes out. `bytesSent` is the new amount since the last call.
    func urlSession(
        _ session: URLSession,
        task: URLSessionTask,
        didSendBodyData bytesSent: Int64,
        totalBytesSent: Int64,
        totalBytesExpectedToSend: Int64
    ) {
        sent.withLock { $0 += bytesSent }
    }

    /// Called once when a task ends, with or without an error. Wakes its `run` call.
    func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: (any Error)?) {
        // `removeValue` returns the value it removed, or `nil` if there was none.
        // Removing makes sure each continuation resumes exactly once; resuming
        // twice would crash.
        guard let continuation = waiting.withLock({ $0.removeValue(forKey: ObjectIdentifier(task)) }) else {
            return
        }
        if let error {
            // A cancel is how every transfer ends at the deadline, so it isn't a failure.
            if (error as? URLError)?.code != .cancelled {
                failure.withLock { if $0 == nil { $0 = error } }
            }
            continuation.resume(throwing: error)
        } else if let status = (task.response as? HTTPURLResponse)?.statusCode, !(200..<300).contains(status) {
            let error = BadStatus(code: status)
            failure.withLock { if $0 == nil { $0 = error } }
            continuation.resume(throwing: error)
        } else {
            continuation.resume()
        }
    }

    /// Called after `invalidateAndCancel()` once every task has ended.
    ///
    /// A safety net: if any continuation is somehow still waiting, resume it,
    /// because a continuation that's never resumed hangs its `await` forever.
    func urlSession(_ session: URLSession, didBecomeInvalidWithError error: (any Error)?) {
        let leftovers = waiting.withLock { pending in
            defer { pending.removeAll() }
            return Array(pending.values)
        }
        for continuation in leftovers {
            continuation.resume(throwing: CancellationError())
        }
    }
}

/// Measures time to first byte for one request.
///
/// `URLSession` gathers detailed timing ("metrics") for each request and
/// hands it to the task's delegate when the request ends.
final class MetricsCollector: NSObject, URLSessionTaskDelegate, @unchecked Sendable {
    /// Milliseconds from sending the request to the first byte of the reply.
    private let ttfb = Mutex<Double?>(nil)

    /// The measured time to first byte, or `nil` if metrics didn't arrive.
    var timeToFirstByte: Double? {
        ttfb.withLock { $0 }
    }

    /// Stores the time from request start to response start.
    ///
    /// This excludes DNS, TCP and TLS setup, which a reused connection skips anyway.
    func urlSession(_ session: URLSession, task: URLSessionTask, didFinishCollecting metrics: URLSessionTaskMetrics) {
        // A request can take several *transactions* (redirects, retries).
        // The last one is the one that produced the reply.
        guard let transaction = metrics.transactionMetrics.last,
              let start = transaction.requestStartDate,
              let end = transaction.responseStartDate
        else { return }
        ttfb.withLock { $0 = end.timeIntervalSince(start) * 1000 }
    }
}

/// The server replied, but not with a 2xx status.
public struct BadStatus: LocalizedError, Sendable {
    /// The HTTP status code, such as 503.
    public let code: Int

    /// The message the UI shows.
    public var errorDescription: String? {
        switch code {
        case 429:
            "The test server limits the number of tests from your network. Wait a few minutes, or select a different server in Settings."
        default:
            "The test server replied with HTTP \(code)."
        }
    }
}
