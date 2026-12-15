import NamusSyntax

/// What the sensitive decisions of one screen or component decide (spec 8.6), gathered while its members are checked
/// and settled at its end. A decision decides the statements of its block or arm and of the handlers there; at any
/// depth, those of the actions they call and of the buttons of the alerts they show; and, through each component
/// they draw, the handlers and bindings of its views.
struct DecisionGraph: Sendable {
    /// What holds a statement.
    enum Owner: Hashable, Sendable {
        /// The declaration's views and their handlers, and its own `on` handlers.
        case views
        /// An action of the declaration, by name.
        case action(String)
        /// The buttons of an alert of the declaration, by its name.
        case alert(String)
    }

    /// A statement or a binding the table refuses under some decisions, in its owner, under the decisions of its
    /// owner around it.
    private struct Item: Sendable {
        let owner: Owner
        let decided: Decided
        let decisions: [Decision]
    }

    /// A call of an action, or an `alert.show`, in its owner, under the decisions of its owner around it.
    private struct Call: Sendable {
        let from: Owner
        let target: Owner
        let decisions: [Decision]
    }

    private var items: [Item] = []
    private var calls: [Call] = []
    /// The components the views draw, by name.
    private(set) var draws: Set<String> = []

    /// Adds `decided`, which stands in `owner` under `decisions`.
    mutating func add(_ decided: Decided, in owner: Owner, under decisions: [Decision]) {
        items.append(Item(owner: owner, decided: decided, decisions: decisions))
    }

    /// Adds a call of `target` that stands in `owner` under `decisions`.
    mutating func addCall(of target: Owner, in owner: Owner, under decisions: [Decision]) {
        calls.append(Call(from: owner, target: target, decisions: decisions))
    }

    /// Adds a component the views draw.
    mutating func addDraw(of component: String) {
        draws.insert(component)
    }

    /// What the views hold that the table refuses under some decisions: what a decision that draws the declaration,
    /// a component, decides.
    var decidedInViews: [Decided] {
        items.filter { $0.owner == .views }.map(\.decided)
    }

    /// Each statement or binding that decisions of the declaration decide and the table refuses, with those
    /// decisions, in source order. Each gives one N0505, whatever number of decisions refuse it.
    func refused() -> [(decided: Decided, decisions: [Decision])] {
        let reaching = reaching()
        return items.compactMap { item in
            var seen: Set<Decision> = []
            let refusing = (item.decisions + (reaching[item.owner] ?? [])).filter { decision in
                !item.decided.isAllowed(under: decision) && seen.insert(decision).inserted
            }
            return refusing.isEmpty ? nil : (item.decided, refusing)
        }
    }

    /// The decisions that reach each owner through the calls of actions and alerts, at any depth. Each pass adds
    /// what a caller's decisions reach to what it calls; the sets only grow, so a cycle of calls ends.
    private func reaching() -> [Owner: [Decision]] {
        var reaching: [Owner: [Decision]] = [:]
        var changed = true
        while changed {
            changed = false
            for call in calls {
                for decision in (reaching[call.from] ?? []) + call.decisions
                where !(reaching[call.target] ?? []).contains(decision) {
                    reaching[call.target, default: []].append(decision)
                    changed = true
                }
            }
        }
        return reaching
    }
}
