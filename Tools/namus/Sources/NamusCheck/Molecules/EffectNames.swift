/// The names an action's effects give (spec 8.11.3), each by the offset where it is declared: the result names of
/// `let n = try await …` and the names of `catch` blocks visible at a place, and those of them whose reads are D35
/// there. IR 0.1 has one name for a result and one for an error (9.2), so a name reads its own effect's value only
/// where `result` or `error` is still that effect's.
struct EffectNames: Sendable {
    /// The result names visible here.
    private(set) var results: Set<Int> = []
    /// The `catch` names visible here.
    private(set) var caught: Set<Int> = []
    /// The names whose reads are D35 here.
    private(set) var stale: Set<Int> = []

    /// Adds the result name declared at `offset`.
    mutating func addResult(at offset: Int) {
        results.insert(offset)
    }

    /// Adds the `catch` name declared at `offset`.
    mutating func addCatch(at offset: Int) {
        caught.insert(offset)
    }

    /// Past an effect that finishes later: in the statements that lower into its `then`, `result` is its result, so
    /// every result name visible before it reads another effect's.
    mutating func passEffect() {
        stale.formUnion(results)
    }

    /// Into the `catch` block of a `do`: there `error` is its effect's error, so every `catch` name visible outside
    /// it reads another effect's.
    mutating func enterCatch() {
        stale.formUnion(caught)
    }

    /// Whether a read of the name declared at `offset` is D35 here.
    func isStale(_ offset: Int) -> Bool {
        stale.contains(offset)
    }

    /// Whether the name declared at `offset` is a `catch` name.
    func isCatchName(_ offset: Int) -> Bool {
        caught.contains(offset)
    }
}
