/// How far the person got through onboarding: each step they completed or skipped, and whether they finished.
///
/// An ``OnboardingModel`` saves it after every step, so a person who leaves the app halfway comes back to the step
/// they left. It holds no personal data: only steps, by their ``OnboardingStep/id``.
///
/// The app reads it to respect what the person chose: a permission step they skipped is one to explain again only
/// when they use the feature that needs it, never as a reminder.
public struct OnboardingProgress: Sendable, Hashable, Codable {
    /// What the person did at a step.
    public enum Outcome: String, Sendable, Hashable, CaseIterable, Codable {
        /// They went on from it: they continued, or, at a permission step, answered the system's prompt.
        case completed
        /// They chose not to do it now.
        case skipped
    }

    /// Whether the person finished onboarding. Once they have, the flow doesn't show again, even when a later
    /// version of the app adds steps to it.
    public private(set) var isFinished: Bool

    /// The outcome of each step done, by the step's identifier.
    private var outcomes: [String: Outcome]

    /// Creates the progress of a person who hasn't begun.
    public init() {
        isFinished = false
        outcomes = [:]
    }

    /// What the person did at `step`; nil when they haven't done it.
    public func outcome(of step: OnboardingStep) -> Outcome? {
        outcomes[step.id]
    }

    /// Whether the person has done anything yet: finished, or completed or skipped a step.
    public var hasBegun: Bool {
        isFinished || !outcomes.isEmpty
    }

    /// How many steps the person completed.
    var completedCount: Int {
        outcomes.values.count(where: { $0 == .completed })
    }

    /// How many steps the person skipped.
    var skippedCount: Int {
        outcomes.values.count(where: { $0 == .skipped })
    }

    /// Records what the person did at `step`, replacing what they did there before.
    mutating func record(_ outcome: Outcome, for step: OnboardingStep) {
        outcomes[step.id] = outcome
    }

    /// Records that the person finished.
    mutating func markFinished() {
        isFinished = true
    }

    // MARK: Codable

    private enum CodingKeys: String, CodingKey {
        case isFinished = "finished"
        case outcomes
    }

    /// Reads saved progress. An outcome this version doesn't know, written by a later one, is left out, so the step
    /// shows again rather than the progress being lost.
    public init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        isFinished = try container.decodeIfPresent(Bool.self, forKey: .isFinished) ?? false
        let saved = try container.decodeIfPresent([String: String].self, forKey: .outcomes) ?? [:]
        outcomes = saved.compactMapValues(Outcome.init(rawValue:))
    }

    /// Writes the progress for saving.
    public func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(isFinished, forKey: .isFinished)
        try container.encode(outcomes.mapValues(\.rawValue), forKey: .outcomes)
    }
}
