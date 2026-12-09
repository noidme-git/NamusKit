import Foundation

/// The links a radio has open, each with its own ``Mesh/LinkID``, by the role this device plays on it and the device
/// at its other end.
///
/// Over Bluetooth two devices are often linked twice, once in each role, and the system may name the device the same
/// way in both. Keying links by role and device keeps the two apart: each has its own ID, its own datagram length,
/// and closes on its own. A link opened again after it closed gets a new ID.
struct RadioLinkTable<Device: Hashable & Sendable>: Sendable {
    /// The part this device plays on a link.
    enum Role: Hashable, Sendable {
        /// This device connected to the other, and writes to its characteristic.
        case central
        /// The other device connected to this one, and subscribed to its characteristic.
        case peripheral
    }

    /// One end of a link: the role this device plays, and the device at the other end.
    struct Endpoint: Hashable, Sendable {
        var role: Role
        var device: Device
    }

    private var links: [Endpoint: Mesh.LinkID] = [:]
    private var endpoints: [Mesh.LinkID: Endpoint] = [:]

    /// How many links are open.
    var count: Int {
        links.count
    }

    /// Every open link.
    var linkIDs: [Mesh.LinkID] {
        Array(endpoints.keys)
    }

    /// How many links are open in `role`.
    func count(in role: Role) -> Int {
        links.keys.filter { $0.role == role }.count
    }

    /// Opens a link to `device` in `role` with a new ID; returns nil when that link is open already.
    mutating func open(_ role: Role, to device: Device) -> Mesh.LinkID? {
        let endpoint = Endpoint(role: role, device: device)
        guard links[endpoint] == nil else { return nil }
        let link = Mesh.LinkID(UUID())
        links[endpoint] = link
        endpoints[link] = endpoint
        return link
    }

    /// The link to `device` in `role`, if it's open.
    func link(_ role: Role, to device: Device) -> Mesh.LinkID? {
        links[Endpoint(role: role, device: device)]
    }

    /// The role and device of `link`, if it's open.
    func endpoint(of link: Mesh.LinkID) -> Endpoint? {
        endpoints[link]
    }

    /// Closes the link to `device` in `role`; returns its ID, or nil when it wasn't open. The link in the other role
    /// stays open.
    mutating func close(_ role: Role, to device: Device) -> Mesh.LinkID? {
        guard let link = links.removeValue(forKey: Endpoint(role: role, device: device)) else { return nil }
        endpoints[link] = nil
        return link
    }

    /// Closes every link; returns their IDs.
    mutating func removeAll() -> [Mesh.LinkID] {
        defer {
            links.removeAll()
            endpoints.removeAll()
        }
        return linkIDs
    }
}
