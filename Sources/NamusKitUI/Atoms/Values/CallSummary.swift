import Foundation

/// One entry in a list of calls: who, which way, voice or video, how it went, and when.
///
/// The app makes it from its call history, and may fold calls in a row with one person into one entry with a count.
/// With NamusKitCalls, the app records each `Call` as it ends: the call gives the ``direction`` (the same two words)
/// and ``hasVideo``, the ``duration`` from its connected and ended dates, and the ``outcome`` from whether it has a
/// `connectedDate` and the `CallEndReason` in its `state`. An outcome says how the call went for the person viewing,
/// and a reason how it ended, so the words don't always match: an incoming call nobody answered is missed, whoever
/// gave up first.
///
/// | The ended call | Incoming | Outgoing |
/// |---|---|---|
/// | It has a `connectedDate`, however it ended | ``Outcome/answered`` | ``Outcome/answered`` |
/// | `declined`, `declinedElsewhere`, `remoteDeclined` | ``Outcome/declined`` | ``Outcome/declined`` |
/// | `answeredElsewhere` | ``Outcome/answered``, with no duration | |
/// | `hungUp` | ``Outcome/missed`` | ``Outcome/cancelled`` |
/// | `unanswered`, `remoteHungUp`, `silenced`, `busy`, `remoteBusy` | ``Outcome/missed`` | ``Outcome/unanswered`` |
/// | `couldNotConnect`, `connectionLost`, `failed` | ``Outcome/missed`` | ``Outcome/unanswered`` |
///
/// A reason ends only the calls it can: `declined`, `busy`, `silenced` and the ends on another device only incoming
/// ones, and `remoteDeclined` and `remoteBusy` only outgoing ones.
///
/// ```swift
/// CallSummary(id: record.id, name: contact.name, direction: .incoming, outcome: .missed, date: record.date)
/// ```
public struct CallSummary: Sendable, Equatable, Identifiable {
    /// Which way a call went.
    public enum Direction: Sendable, Hashable, CaseIterable {
        /// Made from this device.
        case outgoing
        /// Made to this device.
        case incoming
    }

    /// How a call went.
    public enum Outcome: Sendable, Hashable, CaseIterable {
        /// Answered, and talked.
        case answered
        /// An incoming call nobody answered here.
        case missed
        /// Turned down: by the person viewing for an incoming call, by the other person for an outgoing one.
        case declined
        /// An outgoing call the other person didn't answer.
        case unanswered
        /// An outgoing call the person viewing ended before it was answered.
        case cancelled
    }

    /// The entry's identifier. The kit's logs write it only redacted.
    public var id: String
    /// Who the call was with: a person's or a group's name. A `String`, not a `Text`, since the kit makes initials from
    /// it where there's no picture.
    public var name: String
    /// Their picture; nil to show initials.
    public var image: ImageReference?
    /// What picks the avatar's colour, as for an ``Avatar``. The kit's logs never write it.
    public var colorSeed: String
    /// Which way the call went.
    public var direction: Direction
    /// Whether it was a video call.
    public var hasVideo: Bool
    /// How it went.
    public var outcome: Outcome
    /// How many calls the entry stands for, when the app folds calls in a row into one.
    public var callCount: Int
    /// When the call, or the latest of the calls, began.
    public var date: Date
    /// How long an answered call lasted; nil when the app doesn't know.
    public var duration: Duration?

    /// Creates a call list entry.
    ///
    /// - Parameters:
    ///   - id: The entry's identifier.
    ///   - name: Who the call was with.
    ///   - image: Their picture; none by default.
    ///   - colorSeed: What picks the avatar's colour; the identifier by default.
    ///   - direction: Which way the call went.
    ///   - hasVideo: Whether it was a video call; false by default.
    ///   - outcome: How it went.
    ///   - callCount: How many calls the entry stands for; one by default.
    ///   - date: When the call, or the latest of them, began.
    ///   - duration: How long an answered call lasted; none by default.
    public init(
        id: String,
        name: String,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        direction: Direction,
        hasVideo: Bool = false,
        outcome: Outcome,
        callCount: Int = 1,
        date: Date,
        duration: Duration? = nil
    ) {
        self.id = id
        self.name = name
        self.image = image
        self.colorSeed = colorSeed ?? id
        self.direction = direction
        self.hasVideo = hasVideo
        self.outcome = outcome
        self.callCount = callCount
        self.date = date
        self.duration = duration
    }

    /// The outcome the views show, in the words that fit the call's direction: an incoming call nobody answered here
    /// is ``Outcome/missed`` however it ended, and an outgoing one the other person didn't answer is
    /// ``Outcome/unanswered``.
    var shownOutcome: Outcome {
        switch (direction, outcome) {
        case (.incoming, .unanswered), (.incoming, .cancelled): .missed
        case (.outgoing, .missed): .unanswered
        default: outcome
        }
    }

    /// The length the views show: only for an answered call, and never a negative one.
    var shownDuration: Duration? {
        guard shownOutcome == .answered, let duration, duration >= .zero else { return nil }
        return duration
    }

    /// How many calls the views count: at least the one.
    var shownCallCount: Int {
        max(callCount, 1)
    }
}
