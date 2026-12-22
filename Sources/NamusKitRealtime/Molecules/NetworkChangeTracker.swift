/// Follows the device's network path to tell when the network in use has changed for good.
///
/// A change is another network, or a network back after a time with none, even the same one: a socket opened before
/// the outage may not have survived it. Path updates come in bursts as a device moves between networks, so a change
/// counts only once it has held for the settle time: a network that flips back within it is no change, and one seen
/// again keeps the time it first came. The first network seen is where things start, not a change. Only the network
/// counts: a path whose cost alone changed, such as Low Data Mode turned on, is the same network.
struct NetworkChangeTracker {
    /// How long a new network must hold before it counts as a change.
    let settleTime: Duration

    /// The network sockets are taken to be on; `nil` before the first network.
    private(set) var current: NetworkPath?
    /// The path reported last; `nil` before the first.
    private(set) var latest: NetworkPath?
    /// Whether no network was seen since ``current`` was taken.
    private var lost = false
    /// A network that isn't ``current``, and when it first came.
    private var pending: (path: NetworkPath, since: Duration)?

    init(settleTime: Duration) {
        self.settleTime = max(.zero, settleTime)
    }

    /// Whether the device has a usable network: as far as anyone knows, before the first path.
    var isAvailable: Bool {
        latest?.isAvailable ?? true
    }

    /// When a pending change will have held for the settle time; `nil` with none pending.
    var settleDeadline: Duration? {
        pending.map { $0.since + settleTime }
    }

    /// Takes a reported path.
    ///
    /// - Returns: When the change began, if `path` completes one; otherwise `nil`.
    mutating func observe(_ path: NetworkPath, at now: Duration) -> Duration? {
        let isFirst = latest == nil
        latest = path
        guard path.isAvailable else {
            lost = true
            pending = nil
            return nil
        }
        if isFirst {
            current = path
            return nil
        }
        if let current, path.isOnSameNetwork(as: current), !lost {
            // Back where it was: what was pending was a flip.
            pending = nil
            return nil
        }
        if pending?.path.isOnSameNetwork(as: path) != true {
            pending = (path, now)
        }
        return settle(at: now)
    }

    /// Commits a pending change once it has held for the settle time.
    ///
    /// - Returns: When the change began, if it has held long enough; otherwise `nil`.
    mutating func settle(at now: Duration) -> Duration? {
        guard let pending, now >= pending.since + settleTime else {
            return nil
        }
        current = pending.path
        lost = false
        self.pending = nil
        return pending.since
    }
}
