import NamusKitCore

/// A source whose answers come from a closure the app gives: the way to hand in the app's own knowledge, such as its
/// contacts, without this kit importing the kit that keeps them.
///
/// ```swift
/// let contacts = ClosureTrustSource { people in
///     await contactBook.trustSignals(for: people)
/// }
/// ```
///
/// It asks the closure each time it's asked, and keeps nothing. Pure adapter code: it doesn't log, and the closure
/// logs what it does.
public struct ClosureTrustSource: TrustSource {
    /// The closure that answers.
    private let answer: @Sendable (Set<PersonID>) async throws -> [PersonID: TrustSignals]

    /// Creates a source that answers with `signals`.
    ///
    /// - Parameter signals: What the app knows of each of the people it's given, keyed by person, leaving out those it
    ///   knows nothing of; it throws when it can't answer, such as ``TrustError/unavailable``.
    public init(_ signals: @escaping @Sendable (Set<PersonID>) async throws -> [PersonID: TrustSignals]) {
        answer = signals
    }

    /// What the closure knows of each of `people`.
    ///
    /// - Throws: What the closure throws.
    public func signals(for people: Set<PersonID>) async throws -> [PersonID: TrustSignals] {
        try await answer(people)
    }
}
