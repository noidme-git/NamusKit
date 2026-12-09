/// Tells a connection which network the device is on, so it can wait while there's none and move to a new one when
/// it changes.
///
/// ``SystemNetworkMonitor`` watches the system's network path; ``ScriptedNetworkMonitor`` reports the paths a test
/// sets.
public protocol NetworkMonitor: Sendable {
    /// The device's network path now, and then each time it changes, until the task iterating the stream stops.
    func pathUpdates() -> AsyncStream<NetworkPath>
}

/// The network the device sends traffic over, as the system reports it.
///
/// Two paths are equal when they're on the same network. A connection compares them to tell when the device has
/// moved to another network, such as from Wi-Fi to cellular, or from one Wi-Fi network to another.
public struct NetworkPath: Sendable, Hashable {
    /// A kind of network interface.
    public enum Interface: Sendable, Hashable {
        /// A Wi-Fi network.
        case wifi
        /// A cellular network.
        case cellular
        /// A wired Ethernet network.
        case wiredEthernet
        /// Any other kind, such as a network reached only through a VPN.
        case other
    }

    /// The kind of interface traffic goes over, or `nil` when the device has no usable network.
    public let interface: Interface?

    /// Tells apart two networks of the same kind, such as two Wi-Fi networks: the same value for the same network,
    /// and `nil` when the monitor can't tell networks of one kind apart.
    ///
    /// It identifies a network only for as long as the monitor that reported it lives, and is meant for comparing, not
    /// for showing, storing or logging.
    public let identifier: String?

    /// Creates a path.
    ///
    /// - Parameters:
    ///   - interface: The kind of interface traffic goes over, or `nil` for no usable network.
    ///   - identifier: Tells apart networks of the same kind; `nil` when they can't be told apart.
    public init(interface: Interface?, identifier: String? = nil) {
        self.interface = interface
        self.identifier = interface == nil ? nil : identifier
    }

    /// No usable network.
    public static let unavailable = NetworkPath(interface: nil)

    /// Whether the device has a usable network.
    public var isAvailable: Bool {
        interface != nil
    }

    /// The kind of network, such as "wifi", or "unavailable", for logs: never the network's identifier.
    var interfaceName: String {
        switch interface {
        case .wifi: "wifi"
        case .cellular: "cellular"
        case .wiredEthernet: "wired ethernet"
        case .other: "other"
        case nil: "unavailable"
        }
    }
}
