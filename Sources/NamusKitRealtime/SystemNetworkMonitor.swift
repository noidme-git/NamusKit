import CryptoKit
import Foundation
import Network

/// Watches the system's network path with `NWPathMonitor`.
///
/// Each stream from ``pathUpdates()`` runs its own path monitor, which stops when the task iterating the stream does.
/// A path that needs a connection to be set up first, such as a VPN on demand, counts as available: opening a socket
/// sets it up.
///
/// Wi-Fi and wired networks are told apart by their gateways, so moving from one Wi-Fi network to another is a change.
/// Cellular networks aren't: their gateways can change as the device moves, without the network changing.
public struct SystemNetworkMonitor: NetworkMonitor {
    /// Creates a monitor.
    public init() {}

    /// The system's network path now, and then each time it changes.
    public func pathUpdates() -> AsyncStream<NetworkPath> {
        let (stream, continuation) = AsyncStream.makeStream(of: NetworkPath.self, bufferingPolicy: .bufferingNewest(8))
        let monitor = NWPathMonitor()
        monitor.pathUpdateHandler = { path in
            continuation.yield(NetworkPath(path))
        }
        continuation.onTermination = { _ in
            monitor.cancel()
        }
        monitor.start(queue: DispatchQueue(label: "network-path-monitor"))
        return stream
    }
}

extension NetworkPath {
    /// The kinds of interface a path is checked for, in the order the system prefers them.
    private static let interfaceTypes: [(NWInterface.InterfaceType, Interface)] = [
        (.wifi, .wifi), (.cellular, .cellular), (.wiredEthernet, .wiredEthernet),
    ]

    /// The path the system reports, with the network it's on.
    init(_ path: NWPath) {
        guard path.status != .unsatisfied else {
            self = .unavailable
            return
        }
        let interface = Self.interfaceTypes.first { path.usesInterfaceType($0.0) }?.1 ?? .other
        switch interface {
        case .wifi, .wiredEthernet:
            self.init(interface: interface, identifier: Self.identifier(of: path))
        case .cellular, .other:
            self.init(interface: interface)
        }
    }

    /// A short hash of the interface in use and its gateways: the same for the same network, and revealing neither.
    private static func identifier(of path: NWPath) -> String {
        var hash = SHA256()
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
