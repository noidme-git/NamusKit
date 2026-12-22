import NamusKitRealtime

/// What using the network the device is on costs the person: what a ``DownloadPolicy`` weighs before downloading
/// without being asked.
///
/// The app tells a ``MediaViewerModel`` each time its network monitor reports a path, from the same monitor its
/// connections follow:
///
/// ```swift
/// for await path in networkMonitor.pathUpdates() {
///     viewer.network = NetworkCost(path)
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

    /// The cost of the network on `path`; nil while the device has no usable network.
    ///
    /// Low Data Mode makes a network constrained, whatever it is; otherwise one the system calls expensive is metered.
    public init?(_ path: NetworkPath) {
        guard path.isAvailable else { return nil }
        self.init(isExpensive: path.isExpensive, isConstrained: path.isConstrained)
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
