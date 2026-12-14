/// What a name resolves to (spec 8.4), as the checked model keeps it for lowering.
package enum Resolution: Hashable, Sendable {
    /// A parameter of the declaration.
    case parameter(String)
    /// A `state` of the screen or the component.
    case state(String)
    /// A `state` of the manifest.
    case appState(String)
    /// A `source` of the screen.
    case source(String)
    /// An `action` of the declaration.
    case action(String)
    /// An `alert` of the declaration.
    case alert(String)
    /// A name a `for`, a `match` arm, a lambda, a `let` or a `catch` gives.
    case local(String)
    /// A root of the language: `app`, `settings` or `env`.
    case root(String)
    /// An effect area of the language.
    case effectArea(String)
    /// The first name of a capability of the vocabulary.
    case capability(String)
    /// A library file of the project, by its base name.
    case library(String)
    /// An endpoint of a library file.
    case endpoint(library: String, name: String)
    /// An effect of an effect area or of a capability, such as `navigate.push`.
    case effect(String)
    /// A screen of the project, or a native screen of the vocabulary.
    case screen(String)
    /// A component of the project.
    case component(String)
    /// An atom of the vocabulary.
    case atom(String)
    /// A field of a record, a value of `env` or of the settings file, or a member of a built-in value.
    case field(String)
    /// A built-in function (8.5.6).
    case function(String)
    /// A case of an enumeration, or an entry of the manifest, written as an implicit member.
    case enumerationCase(String)
}
