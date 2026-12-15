/// A name that is no value, which only a path continues (spec 8.4.2): a root, an effect area, a capability's first
/// name or a library file; and what a path of them names when it ends at an effect or an endpoint, which only a call
/// continues.
enum Namespace: Hashable, Sendable {
    /// A root of the language: `app`, `settings` or `env`.
    case root(Root)
    /// An effect area of the language, such as `navigate`: the first name of a ``BuiltInEffect``.
    case effectArea(String)
    /// The first name of one or more capabilities of the vocabulary, such as `camera`.
    case capabilities(String)
    /// A library file of the project, by its base name.
    case library(String)
    /// An effect of an effect area or a capability, by its qualified name, such as `navigate.push`.
    case effect(String)
    /// An endpoint of a library file.
    case endpoint(library: String, name: String)
}
