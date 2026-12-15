/// What a member of a declaration is (spec 5.4), for the table of which declarations take it.
enum MemberKind: Hashable, Sendable {
    /// A property: a name, `:` and a value.
    case property
    /// The clause `uses`.
    case uses
    /// The clause `may`.
    case may
    /// The clause `must`.
    case must
    /// The clause `never`.
    case never
    /// The clause `needs`.
    case needs
    /// The clause `limits`.
    case limits
    /// `example`.
    case example
    /// `event`.
    case event
    /// `source`.
    case source
    /// `derived`.
    case derived
    /// `action`.
    case action
    /// `state`.
    case state
    /// `persist state`.
    case persistedState
    /// `on`: a handler.
    case handler
    /// `alert`.
    case alert
    /// `preview`.
    case preview
    /// `body`.
    case body
    /// `toolbar`.
    case toolbar
    /// `bottom`.
    case bottom
    /// A view statement among members: a component's root view.
    case view
    /// `says`.
    case says
    /// A `gen` region.
    case gen
    /// `instructions`.
    case instructions
    /// `asks`.
    case asks
    /// A manifest's entry.
    case entry
    /// A statement of a function.
    case statement
}
