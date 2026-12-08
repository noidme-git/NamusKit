import Foundation

/// The system's Accepts of calls that came in, each held until its call connects.
///
/// While an Accept is held the system's screen says "Connecting…", and its call timer starts as the Accept is let go,
/// so holding it until the media is through shows the same time as the other side. The system gives up on an Accept
/// it waits too long for, and ends the call, so each is let go ``margin`` before that, and the call goes on.
///
/// The rules, kept apart from CallKit so they're tested on their own:
///
/// - An Accept for a call that connected already, as when the person answered in the app and the system's Accept
///   followed late, is let go at once, with the date the call connected.
/// - A second Accept for a call replaces the first, which is let go.
/// - A call that ends fails its held Accept.
struct HeldAnswers<Answer> {
    private var held: [UUID: Answer] = [:]
    /// When the calls connected, kept until they end, for an Accept that comes after.
    private var connectedDates: [UUID: Date] = [:]

    /// How long before the system gives up on an Accept it's let go.
    static var margin: Duration {
        .seconds(5)
    }

    /// How long to hold an Accept the system gives up on at `timeoutDate`: until ``margin`` before then, and not at
    /// all when that's passed.
    static func wait(until timeoutDate: Date, now: Date) -> Duration {
        max(.zero, .seconds(timeoutDate.timeIntervalSince(now)) - margin)
    }

    /// When call `id` connected, for an Accept that comes after it did; nil when it hasn't.
    func connectedDate(of id: UUID) -> Date? {
        connectedDates[id]
    }

    /// Holds `answer`, the Accept of call `id`, until the call connects.
    ///
    /// - Returns: An earlier Accept of the call this one replaces, to let go now.
    mutating func hold(_ answer: Answer, for id: UUID) -> Answer? {
        held.updateValue(answer, forKey: id)
    }

    /// Call `id` connected at `date`.
    ///
    /// - Returns: Its held Accept, to let go with `date`.
    mutating func connect(_ id: UUID, at date: Date) -> Answer? {
        connectedDates[id] = date
        return held.removeValue(forKey: id)
    }

    /// Stops holding the Accept of call `id`, as its time ran out or the system gave up on it.
    ///
    /// - Returns: The Accept, if one was held.
    mutating func release(_ id: UUID) -> Answer? {
        held.removeValue(forKey: id)
    }

    /// Call `id` ended.
    ///
    /// - Returns: Its held Accept, to fail.
    mutating func end(_ id: UUID) -> Answer? {
        connectedDates[id] = nil
        return held.removeValue(forKey: id)
    }

    /// Forgets every call, as the system's call service reset.
    ///
    /// - Returns: The Accepts that were held.
    mutating func removeAll() -> [Answer] {
        defer {
            held = [:]
            connectedDates = [:]
        }
        return Array(held.values)
    }
}
