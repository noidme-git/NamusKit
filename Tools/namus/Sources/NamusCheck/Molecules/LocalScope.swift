/// The scopes that enclose a place inside a declaration's body (spec 8.4.1), innermost last, and the names and
/// paths proven present there (8.5.8). A value: each block gets its own copy, so leaving a block leaves its names.
struct LocalScope: Sendable {
    /// The frames, outermost first: a `for`, a `match` arm, a lambda, a `let` result or a `catch` each add one.
    private(set) var frames: [[String: Symbol]] = []
    /// The names and paths proven present here, such as `name` or `order.note`.
    var proven: Set<String> = []
    /// Whether the place is an action, where effects may be called as statements (8.11.2).
    var isAction = false
    /// What runs the list of actions the place is in, when it is in one (0.1 §8).
    var trigger: Trigger?
    /// The result and `catch` names visible here, and which of them read another effect's value (8.11.3).
    var effectNames = EffectNames()
    /// The sensitive decisions of the declaration whose block or arm holds the place (8.6), outermost first.
    var decisions: [Decision] = []
    /// What holds the statements here: the views, an action or an alert's buttons (8.6).
    var owner = DecisionGraph.Owner.views
    /// The `for` views that enclose the place, outermost first: where each one's position name is declared, or nil
    /// for one that names no position (8.10.4).
    var fors: [Int?] = []

    /// The innermost symbol named `name`, if a frame holds one.
    func lookup(_ name: String) -> Symbol? {
        for frame in frames.reversed() {
            if let symbol = frame[name] { return symbol }
        }
        return nil
    }

    /// Every name the frames hold.
    var names: [String] { frames.flatMap(\.keys) }

    /// The scope with a new innermost frame that holds `symbols`.
    func adding(_ symbols: [Symbol]) -> LocalScope {
        var scope = self
        scope.frames.append(Dictionary(symbols.map { ($0.name, $0) }) { first, _ in first })
        return scope
    }

    /// Whether the position name declared at `offset` is the position of a `for` that another `for` here is nested
    /// in (8.10.4). The IR names every position `index` (9.2), so a read of it there would read the inner one.
    func isEnclosingPosition(declaredAt offset: Int) -> Bool {
        guard let index = fors.firstIndex(of: offset) else { return false }
        return index < fors.count - 1
    }

    /// The scope with `paths` proven present too.
    func proving(_ paths: Set<String>) -> LocalScope {
        var scope = self
        scope.proven.formUnion(paths)
        return scope
    }
}
