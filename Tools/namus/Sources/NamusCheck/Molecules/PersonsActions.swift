import NamusSyntax

/// Which actions of one declaration a person's own action runs (0.1 §8), for the capabilities that run only from
/// one. A list run from another event, such as `appear`, isn't a person's action, and neither is any action it runs,
/// directly or through other actions. So the uses of such capabilities in actions are kept until every list of the
/// declaration is checked.
struct PersonsActions: Sendable {
    /// A use, in an action, of a capability that runs only from a person's own action.
    struct Use: Sendable {
        /// The capability's name.
        let name: String
        /// The action the call is in.
        let action: String
        /// The callee.
        let callee: SourceSpan
    }

    /// The actions that a list run from another event runs itself.
    private var runFromOtherEvents: Set<String> = []
    /// The uses, in the order found.
    private var uses: [Use] = []

    /// Notes `actions`, which a list run from another event runs.
    mutating func addRunFromOtherEvent(_ actions: Set<String>) {
        runFromOtherEvents.formUnion(actions)
    }

    /// Notes a use of the capability `name` at `callee`, in `action`.
    mutating func addUse(_ name: String, in action: String, at callee: SourceSpan) {
        uses.append(Use(name: name, action: action, callee: callee))
    }

    /// The uses whose action a list run from another event runs, directly or through other actions, with `runs` the
    /// actions each action runs itself.
    func usesOutsidePersonsActions(runs: [String: Set<String>]) -> [Use] {
        var reached = runFromOtherEvents
        var pending = Array(runFromOtherEvents)
        while let action = pending.popLast() {
            for next in runs[action] ?? [] where reached.insert(next).inserted { pending.append(next) }
        }
        return uses.filter { reached.contains($0.action) }
    }
}
