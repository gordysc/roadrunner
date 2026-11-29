import Foundation

/// Who runs the test server.
public enum SpeedTestProvider: String, CaseIterable, Codable, Sendable {
    /// Apple's CDN, the same servers as macOS's `networkQuality` command.
    ///
    /// The default. Its download is a single 4 GB file, so a test makes very
    /// few requests and doesn't trip rate limits, even on gigabit links.
    case apple
    /// Cloudflare's `speed.cloudflare.com` endpoints.
    ///
    /// Cloudflare limits large downloads per IP address. After a few tests on
    /// a fast link, it slows or refuses them for a while.
    case cloudflare

    /// The provider's name, such as `"Apple"`.
    public var title: String {
        switch self {
        case .apple: "Apple"
        case .cloudflare: "Cloudflare"
        }
    }
}

/// The URLs for one test run, worked out before it starts.
struct Endpoints: Sendable {
    /// A URL with a tiny reply, for pings.
    let ping: URL
    /// A URL with a large reply, for the download test.
    let download: URL
    /// A URL that accepts a POST body, for the upload test.
    let upload: URL
    /// Requests each stream keeps in flight.
    ///
    /// One is enough when each download is huge. With small downloads, a
    /// second request hides the gap between one reply and the next request.
    let requestsPerStream: Int
    /// The server that will answer, if known.
    let server: ServerInfo?
}

extension Endpoints {
    /// Reads Apple's `networkQuality` config JSON.
    ///
    /// The config (at `https://mensura.cdn-apple.com/api/v1/gm/config`) names
    /// the nearest edge server and the URLs to use, such as:
    ///
    /// ```json
    /// {"test_endpoint": "usdal2-edge-fx-011.aaplimg.com",
    ///  "urls": {"small_https_download_url": "…/small",
    ///           "large_https_download_url": "…/large",
    ///           "https_upload_url": "…/slurp"}}
    /// ```
    ///
    /// - Parameter data: The JSON body.
    /// - Returns: The endpoints, with one request per stream.
    /// - Throws: `DecodingError` if the JSON doesn't have the expected shape.
    static func apple(config data: Data) throws -> Endpoints {
        let config = try JSONDecoder().decode(AppleConfig.self, from: data)
        return Endpoints(
            ping: config.urls.small,
            download: config.urls.large,
            upload: config.urls.upload,
            requestsPerStream: 1,
            // `flatMap` on an Optional: run the failable init only if there's
            // an endpoint name, and give `nil` either way it fails.
            server: config.testEndpoint.flatMap { ServerInfo(appleEndpoint: $0) }
        )
    }

    /// Cloudflare's endpoints under a base URL.
    ///
    /// - Parameters:
    ///   - base: Normally `https://speed.cloudflare.com`.
    ///   - downloadBytes: Bytes per download request.
    ///   - server: The data centre, if the trace request worked.
    /// - Returns: The endpoints, with two requests per stream.
    static func cloudflare(base: URL, downloadBytes: Int, server: ServerInfo?) -> Endpoints {
        /// Builds `base/__down?bytes=N`.
        func down(_ bytes: Int) -> URL {
            base.appending(path: "__down").appending(queryItems: [URLQueryItem(name: "bytes", value: String(bytes))])
        }
        return Endpoints(
            ping: down(0),
            download: down(downloadBytes),
            upload: base.appending(path: "__up"),
            requestsPerStream: 2,
            server: server
        )
    }
}

/// The parts of Apple's config JSON that Roadrunner uses.
///
/// `Decodable` lets `JSONDecoder` fill this struct from JSON by matching keys
/// to property names. `CodingKeys` maps the JSON's snake_case keys onto them.
private struct AppleConfig: Decodable {
    /// The URLs block.
    struct URLs: Decodable {
        /// A one-byte download, for pings.
        let small: URL
        /// A 4 GB download.
        let large: URL
        /// The upload sink.
        let upload: URL

        /// JSON key names for each property.
        enum CodingKeys: String, CodingKey {
            case small = "small_https_download_url"
            case large = "large_https_download_url"
            case upload = "https_upload_url"
        }
    }

    /// The edge server's host name. Optional: the JSON might leave it out.
    let testEndpoint: String?
    /// The URLs to use.
    let urls: URLs

    /// JSON key names for each property.
    enum CodingKeys: String, CodingKey {
        case testEndpoint = "test_endpoint"
        case urls
    }
}
