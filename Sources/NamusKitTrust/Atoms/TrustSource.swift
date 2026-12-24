import NamusKitCore

/// Something that knows signals about people, such as the app's contacts, a server's first-seen dates, or the marks
/// issuers publish: the seam an app hands its knowledge in through, so the kit imports no contacts or network kit.
///
/// A source answers for the people it was asked about that it knows anything of, and leaves out the rest. It may
/// throw when it can't answer, such as ``TrustError/unavailable``. Its answer is one view among the app's sources:
/// each tells what it knows, and their answers are merged with ``TrustSignals/merging(_:)``.
public protocol TrustSource: Sendable {
    /// What the source knows of each of `people`, keyed by person: nothing for a person it knows nothing of.
    ///
    /// - Throws: The source's error when it can't answer, such as ``TrustError/unavailable``.
    func signals(for people: Set<PersonID>) async throws -> [PersonID: TrustSignals]
}
