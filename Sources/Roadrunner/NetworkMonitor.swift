import Foundation
import Network
import Observation

/// Watches how the Mac is connected: Wi-Fi, Ethernet, and so on.
///
/// `NWPathMonitor` calls us whenever the route to the internet changes, such
/// as plugging in a cable or dropping off Wi-Fi.
///
/// `@Observable` makes SwiftUI views that read `kind` redraw when it changes.
/// `@MainActor` keeps every read and write on the main thread, where views live.
@MainActor
@Observable
final class NetworkMonitor {
    /// A kind of connection.
    enum Kind: Equatable {
        /// Wireless LAN.
        case wifi
        /// A cable.
        case ethernet
        /// A phone's mobile data, such as an iPhone hotspot over USB.
        case cellular
        /// Some other interface, such as a VPN-only route.
        case other
        /// No route to the internet.
        case offline

        /// A short label, such as `"Wi-Fi"`.
        var label: String {
            switch self {
            case .wifi: "Wi-Fi"
            case .ethernet: "Ethernet"
            case .cellular: "Cellular"
            case .other: "Network"
            case .offline: "Offline"
            }
        }

        /// The SF Symbol for this kind.
        var symbol: String {
            switch self {
            case .wifi: "wifi"
            case .ethernet: "cable.connector.horizontal"
            case .cellular: "antenna.radiowaves.left.and.right"
            case .other: "network"
            case .offline: "wifi.slash"
            }
        }
    }

    /// The current connection kind.
    private(set) var kind: Kind = .other

    /// The interface the traffic goes over, such as `"en0"`.
    private(set) var interfaceName: String?

    /// The system monitor. Kept so it lives as long as this object.
    private let monitor = NWPathMonitor()

    /// Starts watching.
    init() {
        // The handler runs on the background queue given to `start` below,
        // not the main thread. So it reads what it needs from the path there,
        // then hops to the main actor to store it.
        //
        // `[weak self]`: the monitor (owned by `self`) keeps this closure, so
        // a strong `self` here would form a cycle and neither would ever be freed.
        monitor.pathUpdateHandler = { [weak self] path in
            let kind: Kind
            if path.status != .satisfied {
                kind = .offline
            } else if path.usesInterfaceType(.wiredEthernet) {
                kind = .ethernet
            } else if path.usesInterfaceType(.wifi) {
                kind = .wifi
            } else if path.usesInterfaceType(.cellular) {
                kind = .cellular
            } else {
                kind = .other
            }
            let name = path.availableInterfaces.first?.name
            Task { @MainActor in
                self?.kind = kind
                self?.interfaceName = name
            }
        }
        monitor.start(queue: DispatchQueue(label: "roadrunner.network-monitor"))
    }
}
