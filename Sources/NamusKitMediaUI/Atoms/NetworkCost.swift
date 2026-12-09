import Network

/// What using the network the device is on costs the person: what a ``DownloadPolicy`` weighs before downloading
/// without being asked.
///
/// The app tells a ``MediaViewerModel`` each time its network monitor reports a change, most simply from the system's
/// path:
///
/// ```swift
/// monitor.pathUpdateHandler = { path in
///     Task { @MainActor in viewer.network = NetworkCost(path) }
/// }
/// ```
public enum NetworkCost: Sendable, Hashable, CaseIterable {
    /// A network the person doesn't pay for by the amount they use, such as Wi-Fi or a wired network.
    case unmetered
    /// A network that may cost the person by the amount they use, such as cellular data or a phone's hotspot: one the
    /// system calls expensive.
    case metered
    /// A network the person asked apps to use less of, with Low Data Mode: nothing downloads on it without being
    /// asked.
    case constrained

    /// The cost of the network on `path`; nil until the path is satisfied: while it has no network, and while it waits
    /// for a connection to set one up, as an on-demand VPN does.
    ///
    /// Low Data Mode makes a network constrained, whatever it is; otherwise one the system calls expensive is metered.
    public init?(_ path: NWPath) {
        self.init(status: path.status, isExpensive: path.isExpensive, isConstrained: path.isConstrained)
    }

    /// The cost of a network whose path has `status`: nil unless it's satisfied.
    init?(status: NWPath.Status, isExpensive: Bool, isConstrained: Bool) {
        guard status == .satisfied else { return nil }
        self.init(isExpensive: isExpensive, isConstrained: isConstrained)
    }

    /// The cost of a network the system calls expensive or not, and constrained or not: constrained first, as Low Data
    /// Mode is the person's own wish.
    init(isExpensive: Bool, isConstrained: Bool) {
        if isConstrained {
            self = .constrained
        } else if isExpensive {
            self = .metered
        } else {
            self = .unmetered
        }
    }

    /// The cost's name, for logs.
    var logName: String {
        switch self {
        case .unmetered: "unmetered"
        case .metered: "metered"
        case .constrained: "constrained"
        }
    }
}
