import Foundation

/// The connections a radio is making as a central, from asking for one until its link is ready, each held to a time
/// limit, and all within the most connections the radio makes.
///
/// Over Bluetooth a connection attempt never ends on its own: one to a device that left, or whose address changed,
/// would wait for ever and hold one of the radio's connections. So each attempt has a deadline, `timeout` after it
/// began; once that passes, the radio gives the attempt up and its room is free again. Attempts count against the
/// limit together with the links open as a central, so the two never pass it.
///
/// Each attempt keeps the radio's handle on its device, `Target`, to cancel it with. Times are on a monotonic clock.
struct ConnectionAttempts<Device: Hashable & Sendable, Target> {
    fileprivate struct Attempt {
        var target: Target
        var deadline: Duration
    }

    /// The most connections as a central: attempts and open links together.
    let limit: Int
    /// How long an attempt may take.
    let timeout: Duration
    private var attempts: [Device: Attempt] = [:]

    init(limit: Int, timeout: Duration) {
        self.limit = max(1, limit)
        self.timeout = timeout
    }

    /// How many attempts are under way.
    var count: Int {
        attempts.count
    }

    /// When the next attempt runs out of time, if any is under way.
    var nextDeadline: Duration? {
        attempts.values.map(\.deadline).min()
    }

    /// Whether an attempt to `device` is under way.
    func contains(_ device: Device) -> Bool {
        attempts[device] != nil
    }

    /// Begins an attempt to `device` at `now`, when there's room beside the `linked` links open as a central; returns
    /// false when there's none. An attempt to it already under way goes on as it is.
    mutating func begin(_ device: Device, target: Target, linked: Int, at now: Duration) -> Bool {
        guard attempts[device] == nil else { return true }
        guard attempts.count + linked < limit else { return false }
        attempts[device] = Attempt(target: target, deadline: now + timeout)
        return true
    }

    /// Ends the attempt to `device`, which made its link or failed, and returns its target; nil when none was under
    /// way.
    @discardableResult
    mutating func end(_ device: Device) -> Target? {
        attempts.removeValue(forKey: device)?.target
    }

    /// Ends the attempts that ran out of time by `now`, and returns their targets, to cancel.
    mutating func removeExpired(at now: Duration) -> [Target] {
        let expired = attempts.filter { $0.value.deadline <= now }
        for device in expired.keys {
            attempts[device] = nil
        }
        return expired.values.map(\.target)
    }

    /// Ends every attempt, and returns their targets, to cancel.
    mutating func removeAll() -> [Target] {
        defer { attempts.removeAll() }
        return attempts.values.map(\.target)
    }
}

extension ConnectionAttempts: Sendable where Target: Sendable {}

extension ConnectionAttempts.Attempt: Sendable where Target: Sendable {}
