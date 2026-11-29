import Foundation

/// Saves and loads past results as a JSON file.
public struct HistoryStore: Sendable {
    /// The JSON file.
    public let fileURL: URL

    /// Makes a store for a file.
    ///
    /// - Parameter fileURL: Where to keep the history. Defaults to
    ///   `~/Library/Application Support/Roadrunner/history.json`.
    public init(fileURL: URL = HistoryStore.defaultURL) {
        self.fileURL = fileURL
    }

    /// `~/Library/Application Support/Roadrunner/history.json`.
    public static var defaultURL: URL {
        URL.applicationSupportDirectory
            .appending(path: "Roadrunner", directoryHint: .isDirectory)
            .appending(path: "history.json")
    }

    /// Reads the saved results.
    ///
    /// - Returns: The results, newest first. An empty list if the file doesn't exist yet.
    /// - Throws: If the file exists but can't be read or decoded.
    public func load() throws -> [SpeedTestResult] {
        guard FileManager.default.fileExists(atPath: fileURL.path) else { return [] }
        let data = try Data(contentsOf: fileURL)
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return try decoder.decode([SpeedTestResult].self, from: data)
            .sorted { $0.date > $1.date }
    }

    /// Replaces the saved results.
    ///
    /// The write is *atomic*: it goes to a temporary file that then replaces
    /// the old one, so a crash mid-write can't leave half a file.
    ///
    /// - Parameter results: Every result to keep.
    /// - Throws: If the folder can't be made or the file can't be written.
    public func save(_ results: [SpeedTestResult]) throws {
        try FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(),
            withIntermediateDirectories: true
        )
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        try encoder.encode(results).write(to: fileURL, options: .atomic)
    }
}
