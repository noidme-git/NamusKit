/// What running a list of actions does, as the rules of 8.11.3 on a block that runs whole see it: whether time passes
/// while it runs, and which states it writes. Each is through the actions it runs too, once ``closing(_:)`` has
/// added them.
struct ActionFacts: Equatable, Sendable {
    /// Whether it holds an effect that finishes later.
    var waits = false
    /// The states it writes, each by its path: a state's name, or `app.` and the name of a state of the manifest.
    var writes: Set<String> = []
    /// The actions of the declaration it runs, by name.
    var runs: Set<String> = []

    /// Adds what `other` does.
    mutating func formUnion(_ other: ActionFacts) {
        waits = waits || other.waits
        writes.formUnion(other.writes)
        runs.formUnion(other.runs)
    }

    /// The facts of each action, from what each does itself, with what the actions it runs do added. A change to
    /// one action's facts is passed on to the actions that run it until nothing changes; facts only grow, so a cycle
    /// of runs ends.
    static func closing(_ own: [String: ActionFacts]) -> [String: ActionFacts] {
        var facts = own
        var runners: [String: [String]] = [:]
        for (name, action) in own {
            for run in action.runs { runners[run, default: []].append(name) }
        }
        var pending = own.keys.sorted()
        while let name = pending.popLast() {
            guard let action = facts[name] else { continue }
            for runner in runners[name] ?? [] {
                guard var theirs = facts[runner] else { continue }
                let before = theirs
                theirs.waits = theirs.waits || action.waits
                theirs.writes.formUnion(action.writes)
                if theirs != before {
                    facts[runner] = theirs
                    pending.append(runner)
                }
            }
        }
        return facts
    }
}
