/// Tells a connection which network the device is on, so it can wait while there's none and move to a new one when
/// it changes.
///
/// ``SystemNetworkMonitor`` watches the system's network path; ``ScriptedNetworkMonitor`` reports the paths a test
/// sets.
public protocol NetworkMonitor: Sendable {
    /// The device's network path now, and then each time it changes, until the task iterating the stream stops.
    func pathUpdates() -> AsyncStream<NetworkPath>
}

/// The network the device sends traffic over, and what using it costs, as the system reports it.
///
/// Two paths are equal when they're on the same network at the same cost. A connection compares only their networks
/// to tell when the device has moved to another, such as from Wi-Fi to cellular, or from one Wi-Fi network to
/// another: a change of cost alone, such as Low Data Mode turned on, leaves its sockets where they are.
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

    /// Whether the system calls the network expensive: one that may cost the person by the amount they use, such as
    /// cellular data or a phone's hotspot. Never true without a usable network.
    public let isExpensive: Bool

    /// Whether the person asked apps to use less of the network, with Low Data Mode. Never true without a usable
    /// network.
    public let isConstrained: Bool

    /// Creates a path.
    ///
    /// - Parameters:
    ///   - interface: The kind of interface traffic goes over, or `nil` for no usable network.
    ///   - identifier: Tells apart networks of the same kind; `nil` when they can't be told apart.
    ///   - isExpensive: Whether the system calls the network expensive.
    ///   - isConstrained: Whether Low Data Mode is on for the network.
    public init(
        interface: Interface?,
        identifier: String? = nil,
        isExpensive: Bool = false,
        isConstrained: Bool = false
    ) {
        self.interface = interface
        self.identifier = interface == nil ? nil : identifier
        self.isExpensive = interface != nil && isExpensive
        self.isConstrained = interface != nil && isConstrained
    }

    /// No usable network.
    public static let unavailable = NetworkPath(interface: nil)

    /// Whether the device has a usable network.
    public var isAvailable: Bool {
        interface != nil
    }

    /// Whether `other` is on the same network, whatever either costs.
    func isOnSameNetwork(as other: NetworkPath) -> Bool {
        interface == other.interface && identifier == other.identifier
    }

    /// The kind of network, such as "wifi", or "unavailable", for logs: never the network's identifier.
    var logName: String {
        switch interface {
        case .wifi: "wifi"
        case .cellular: "cellular"
        case .wiredEthernet: "wired ethernet"
        case .other: "other"
        case nil: "unavailable"
        }
    }
}
