/// What runs a list of actions (0.1 §8), which says whether a capability that runs only from a person's own action
/// may run in it.
enum Trigger: Hashable, Sendable {
    /// An event: a person's own action, such as a tap, a pull to refresh or an alert's button; or another, such as
    /// `appear`.
    case event(isPersonsAction: Bool)
    /// An action of the declaration, a named list, which runs from wherever it is called.
    case action(String)
}
