/// What a name, a path or a callee resolves to (spec 8.4), as the checked model keeps it for lowering.
///
/// The first cases are the rows of 9.2's table, in its order, each with what its formula path is made of; the
/// others name what a call runs, draws or builds, and a source, a field or a case a path or a pattern names.
package enum Resolution: Hashable, Sendable {
    /// A parameter `p` of the screen or the component: `params.p`.
    case parameter(String)
    /// A `state` `s` of the screen or the component: `screen.s`.
    case state(String)
    /// A `state` `s` of the manifest, written `app.s`, or `s` inside `app.nms`: `app.s`.
    case appState(String)
    /// `x.isRefreshing` or `x.hasMore`, for the source `x`: `data.x.isRefreshing` or `data.x.hasMore`.
    case sourceStatus(source: String, field: String)
    /// The payload name of `.loaded` in a `match` over the source `x`: `data.x.value`.
    case loadedPayload(source: String)
    /// The payload name of `.failed` in a `match` over the source `x`: `data.x.error.kind`.
    case failedPayload(source: String)
    /// `settings.k`, a value of the settings file: `settings.k`.
    case setting(String)
    /// `env.k`, a value of the environment: `env.k`.
    case environment(String)
    /// The element name `e` of a `for`: `e`.
    case forElement(String)
    /// The position name of a `for`, whatever it is named: `index`.
    case forPosition
    /// A lambda's parameter, whatever it is named: `it`.
    case lambdaParameter
    /// The result name of `let n = try await …`, whatever it is named: `result`.
    case letResult
    /// The name of `catch`, whatever it is named: `error`.
    case catchName

    /// A `source` `x` of the screen, read whole: the subject of a `match` over its phases, or the source a string
    /// names.
    case source(String)
    /// A field `f` of a record or of a built-in value, which Formula writes after what it follows (9.3).
    case field(String)
    /// An `action` of the declaration: the callee of a call statement.
    case action(String)
    /// An `alert` of the declaration, named by the string `alert.show` is given.
    case alert(String)
    /// A case of an enumeration, or an entry of the manifest, written as an implicit member or in a pattern.
    case enumerationCase(String)
    /// A screen of the project, by its TypeName.
    case screen(String)
    /// A native screen of the vocabulary, by its 0.1 identifier (8.9.1).
    case nativeScreen(String)
    /// A component of the project, by its TypeName.
    case component(String)
    /// An atom of the vocabulary, by its TypeName.
    case atom(String)
    /// A built-in function (8.5.6): the callee of a call in an expression.
    case function(String)
    /// A built-in effect, such as `navigate.push`: the callee of an effect call.
    case effect(String)
    /// A capability of the vocabulary, by its qualified name, such as `camera.scan`: the callee of an effect call.
    case capability(String)
    /// An endpoint of a library file: the callee of an effect call, or of a source's value.
    case endpoint(library: String, name: String)
}
