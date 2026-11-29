import Foundation

/// Which server answered the test.
public struct ServerInfo: Codable, Hashable, Sendable {
    /// The site's short code: an airport code such as `"DFW"` for Cloudflare,
    /// or an edge site such as `"usdal2"` for Apple.
    ///
    /// Named `colo` (Cloudflare's word for a data centre) because saved
    /// history uses that JSON key, and renaming it would break old files.
    public let colo: String
    /// The HTTP version the trace request used, such as `"http/2"`.
    public let httpVersion: String?
    /// Who runs the server. `nil` in history saved before Apple was an
    /// option, and those results all came from Cloudflare.
    ///
    /// Swift's generated `Codable` treats an Optional property as allowed to
    /// be missing, which is what keeps those old files readable.
    public let provider: SpeedTestProvider?

    /// Makes a server description.
    ///
    /// - Parameters:
    ///   - colo: The site code.
    ///   - httpVersion: The HTTP version, if known.
    ///   - provider: Who runs the server.
    public init(colo: String, httpVersion: String? = nil, provider: SpeedTestProvider = .cloudflare) {
        self.colo = colo
        self.httpVersion = httpVersion
        self.provider = provider
    }

    /// Reads the body of `https://speed.cloudflare.com/cdn-cgi/trace`.
    ///
    /// The body is `key=value` lines. Only `colo` and `http` are kept; the
    /// body also holds this Mac's public IP, which Roadrunner doesn't store.
    ///
    /// - Parameter trace: The response body.
    /// - Returns: `nil` if there's no `colo` line.
    public init?(trace: String) {
        var fields: [String: String] = [:]
        for line in trace.split(whereSeparator: \.isNewline) {
            // `maxSplits: 1` keeps any later `=` in the value.
            let pair = line.split(separator: "=", maxSplits: 1)
            if pair.count == 2 {
                fields[String(pair[0])] = String(pair[1])
            }
        }
        guard let colo = fields["colo"], !colo.isEmpty else { return nil }
        self.init(colo: colo, httpVersion: fields["http"], provider: .cloudflare)
    }

    /// Reads an Apple edge server name, such as `"usdal2-edge-fx-011.aaplimg.com"`.
    ///
    /// The part before the first `-` is the site: a country (`us`), a metro
    /// (`dal`, Dallas) and a number.
    ///
    /// - Parameter appleEndpoint: The host name from Apple's config.
    /// - Returns: `nil` if the name is empty.
    public init?(appleEndpoint: String) {
        // `split` returns an array of substrings; `first` is Optional because
        // the array could be empty.
        guard let site = appleEndpoint.split(separator: "-").first, !site.isEmpty else { return nil }
        self.init(colo: String(site), provider: .apple)
    }

    /// The server's city, if Roadrunner knows the site code.
    public var city: String? {
        switch provider ?? .cloudflare {
        case .cloudflare:
            return ColoDirectory.cities[colo]
        case .apple:
            // Characters 3–5 of "usdal2" are the metro, "dal".
            guard colo.count >= 5 else { return nil }
            let metro = colo.dropFirst(2).prefix(3).lowercased()
            return ColoDirectory.appleMetros[metro]
        }
    }

    /// `"Apple · Dallas"`, or the site code when the city is unknown.
    public var displayName: String {
        "\((provider ?? .cloudflare).title) · \(city ?? colo)"
    }
}

/// Reads the `Server-Timing` header that Cloudflare's speed endpoints send.
///
/// The header looks like `cfSpeedEdge;dur=5, cfSpeedWorker;dur=16`. Each
/// `dur` is time the server spent before replying. A ping must subtract it,
/// or a busy server would look like a slow network.
public enum ServerTiming {
    /// The sum of every `dur` value in the header, in milliseconds.
    ///
    /// - Parameter header: The header's value. Several headers may be joined with commas.
    /// - Returns: 0 if the header has no durations.
    public static func totalMilliseconds(_ header: String) -> Double {
        header
            .split(separator: ",")
            .flatMap { $0.split(separator: ";") }
            .compactMap { parameter -> Double? in
                let trimmed = parameter.trimmingCharacters(in: .whitespaces)
                guard trimmed.hasPrefix("dur=") else { return nil }
                return Double(trimmed.dropFirst(4))
            }
            .reduce(0, +)
    }
}

/// City names for common server sites.
///
/// Not complete: Cloudflare has hundreds of sites. Unknown codes just show the code.
public enum ColoDirectory {
    /// Airport code to city name.
    public static let cities: [String: String] = [
        // North America
        "ATL": "Atlanta", "BOS": "Boston", "BNA": "Nashville", "CLT": "Charlotte",
        "DEN": "Denver", "DFW": "Dallas", "DTW": "Detroit", "EWR": "Newark",
        "IAD": "Ashburn", "IAH": "Houston", "IND": "Indianapolis", "JAX": "Jacksonville",
        "LAS": "Las Vegas", "LAX": "Los Angeles", "MCI": "Kansas City", "MEM": "Memphis",
        "MIA": "Miami", "MSP": "Minneapolis", "ORD": "Chicago", "PDX": "Portland",
        "PHL": "Philadelphia", "PHX": "Phoenix", "PIT": "Pittsburgh", "RDU": "Raleigh",
        "SAN": "San Diego", "SEA": "Seattle", "SJC": "San Jose", "SLC": "Salt Lake City",
        "SMF": "Sacramento", "STL": "St. Louis", "TPA": "Tampa", "AUS": "Austin",
        "SAT": "San Antonio", "OMA": "Omaha", "ABQ": "Albuquerque", "OKC": "Oklahoma City",
        "YYZ": "Toronto", "YUL": "Montréal", "YVR": "Vancouver", "YYC": "Calgary",
        "MEX": "Mexico City", "QRO": "Querétaro", "HNL": "Honolulu", "ANC": "Anchorage",
        // South America
        "GRU": "São Paulo", "GIG": "Rio de Janeiro", "EZE": "Buenos Aires",
        "SCL": "Santiago", "BOG": "Bogotá", "LIM": "Lima",
        // Europe
        "AMS": "Amsterdam", "ARN": "Stockholm", "BRU": "Brussels", "CDG": "Paris",
        "CPH": "Copenhagen", "DUB": "Dublin", "DUS": "Düsseldorf", "FRA": "Frankfurt",
        "HAM": "Hamburg", "HEL": "Helsinki", "LHR": "London", "MAN": "Manchester",
        "LIS": "Lisbon", "MAD": "Madrid", "BCN": "Barcelona", "MRS": "Marseille",
        "MUC": "Munich", "MXP": "Milan", "FCO": "Rome", "OSL": "Oslo", "PRG": "Prague",
        "VIE": "Vienna", "WAW": "Warsaw", "ZRH": "Zurich", "ATH": "Athens",
        "BUD": "Budapest", "IST": "Istanbul", "EDI": "Edinburgh",
        // Asia-Pacific, Middle East, Africa
        "BOM": "Mumbai", "DEL": "New Delhi", "MAA": "Chennai", "BLR": "Bangalore",
        "SIN": "Singapore", "HKG": "Hong Kong", "NRT": "Tokyo", "KIX": "Osaka",
        "ICN": "Seoul", "TPE": "Taipei", "BKK": "Bangkok", "KUL": "Kuala Lumpur",
        "CGK": "Jakarta", "MNL": "Manila", "SYD": "Sydney", "MEL": "Melbourne",
        "BNE": "Brisbane", "PER": "Perth", "AKL": "Auckland", "DXB": "Dubai",
        "DOH": "Doha", "TLV": "Tel Aviv", "JNB": "Johannesburg", "CPT": "Cape Town",
        "LOS": "Lagos", "NBO": "Nairobi", "CAI": "Cairo",
    ]

    /// Metro code (from an Apple edge name such as `usdal2`) to city name.
    public static let appleMetros: [String: String] = [
        "atl": "Atlanta", "bos": "Boston", "chi": "Chicago", "dal": "Dallas",
        "den": "Denver", "hou": "Houston", "lax": "Los Angeles", "mia": "Miami",
        "msp": "Minneapolis", "nyc": "New York", "phx": "Phoenix", "sea": "Seattle",
        "sjc": "San Jose", "sfo": "San Francisco", "was": "Washington", "tor": "Toronto",
        "lon": "London", "fra": "Frankfurt", "par": "Paris", "ams": "Amsterdam",
        "mad": "Madrid", "mil": "Milan", "sto": "Stockholm", "tyo": "Tokyo",
        "osa": "Osaka", "sin": "Singapore", "hkg": "Hong Kong", "syd": "Sydney",
        "mel": "Melbourne", "sao": "São Paulo",
    ]
}
