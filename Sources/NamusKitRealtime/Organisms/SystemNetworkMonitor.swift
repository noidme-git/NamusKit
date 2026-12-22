import CryptoKit
import Foundation
import NamusKitCore
import Network

/// Watches the system's network path with `NWPathMonitor`.
///
/// Each stream from ``pathUpdates()`` runs its own path monitor, which stops when the task iterating the stream does.
/// A path that needs a connection to be set up first, such as a VPN on demand, counts as available: opening a socket
/// sets it up. Each path carries what its network costs, as the system reports it: whether it's expensive, and
/// whether Low Data Mode is on.
///
/// Wi-Fi and wired networks are told apart by their gateways, so moving from one Wi-Fi network to another is a change.
/// Cellular networks aren't: their gateways can change as the device moves, without the network changing.
///
/// A path's ``NetworkPath/identifier`` is a keyed hash of the interface and its gateways, under a random key each
/// monitor makes for itself: it tells networks apart for as long as the monitor lives, and can't be turned back into
/// the gateways or matched across monitors, runs or devices.
public struct SystemNetworkMonitor: NetworkMonitor {
    /// The key a path's identifier is hashed with, made at random for this monitor alone.
    private let identifierKey: SymmetricKey
    private let log: Log

    /// Creates a monitor.
    ///
    /// - Parameter log: Where the monitor logs, under "realtime.network", when it starts and stops watching and the
    ///   kind of each path the system reports: never a network's identifier or gateways.
    public init(log: Log = .disabled) {
        identifierKey = SymmetricKey(size: .bits256)
        var log = log
        log.category = "realtime.network"
        self.log = log
    }

    /// The system's network path now, and then each time it changes.
    public func pathUpdates() -> AsyncStream<NetworkPath> {
        let (stream, continuation) = AsyncStream.makeStream(of: NetworkPath.self, bufferingPolicy: .bufferingNewest(8))
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { [identifierKey, log] path in
            let reported = NetworkPath(path, identifierKey: identifierKey)
            log.debug("The system reports a \(public: reported.logName) path")
            continuation.yield(reported)
        }
        continuation.onTermination = { [log] _ in
            log.debug("Stopped watching the network path")
            monitor.cancel()
        }
        log.debug("Watching the network path")
        monitor.start(queue: DispatchQueue(label: "network-path-monitor"))
        return stream
    }
}

extension NetworkPath {
    /// The kinds of interface a path is checked for, in the order the system prefers them.
    private static let interfaceTypes: [(NWInterface.InterfaceType, Interface)] = [
        (.wifi, .wifi), (.cellular, .cellular), (.wiredEthernet, .wiredEthernet)
    ]

    /// The path the system reports, with the network it's on, identified under `identifierKey`, and what it costs.
    init(_ path: NWPath, identifierKey: SymmetricKey) {
        guard path.status != .unsatisfied else {
            self = .unavailable
            return
        }
        let interface = Self.interfaceTypes.first { path.usesInterfaceType($0.0) }?.1 ?? .other
        let identifier: String? = switch interface {
        case .wifi, .wiredEthernet: Self.identifier(of: path, key: identifierKey)
        case .cellular, .other: nil
        }
        self.init(
            interface: interface,
            identifier: identifier,
            isExpensive: path.isExpensive,
            isConstrained: path.isConstrained
        )
    }

    /// A short keyed hash of the interface in use and its gateways: the same for the same network under the same key,
    /// and revealing neither.
    private static func identifier(of path: NWPath, key: SymmetricKey) -> String {
        var hash = HMAC<SHA256>(key: key)
        let name = path.availableInterfaces.first { path.usesInterfaceType($0.type) }?.name ?? ""
        hash.update(data: Data(name.utf8))
        for gateway in path.gateways.map(\.debugDescription).sorted() {
            hash.update(data: Data([0]))
            hash.update(data: Data(gateway.utf8))
        }
        return hash.finalize().prefix(8).map { byte in
            String(byte, radix: 16).leftPadded(to: 2)
        }.joined()
    }
}

extension String {
    /// The string with zeros before it, up to `length` characters.
    fileprivate func leftPadded(to length: Int) -> String {
        String(repeating: "0", count: max(0, length - count)) + self
    }
}
