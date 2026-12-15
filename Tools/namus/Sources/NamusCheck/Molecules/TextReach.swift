import NamusSyntax

/// The rule of spec 8.7.1, no words through a `string` parameter, over the whole project. A parameter of a
/// component or a screen reaches a text place when a text place of its declaration reads it, or when an argument
/// of its declaration can give it and goes to a parameter that reaches one in turn. An argument that can give a
/// string literal to a `string` or `string?` parameter that reaches a text place is N1208 at its value. A
/// declaration and its callers may be in any files, so this is gathered file by file and settled once every file
/// is checked.
struct TextReach: Sendable {
    /// A parameter of a component or a screen.
    struct Parameter: Hashable, Sendable {
        /// The name of its declaration.
        let declaration: String
        /// Its own name.
        let name: String
    }

    /// An argument written in a declaration, given to a parameter of a component or a screen.
    struct Argument: Sendable {
        /// The parameter it goes to.
        let target: Parameter
        /// The parameters of its own declaration that its value can give.
        let gives: Set<Parameter>
        /// The file and the span of its value, when the value can give a string literal without an interpolation
        /// and `target` takes a `string` or a `string?`.
        let words: (file: String, span: SourceSpan)?
    }

    /// The parameters a text place of their declaration reads.
    private var read: Set<Parameter> = []
    /// Every argument given to a parameter of a component or a screen.
    private var arguments: [Argument] = []

    /// Adds `parameter`, which a text place of its declaration reads.
    mutating func addRead(_ parameter: Parameter) {
        read.insert(parameter)
    }

    /// Adds an argument.
    mutating func addArgument(_ argument: Argument) {
        arguments.append(argument)
    }

    /// Adds what `other` gathered.
    mutating func formUnion(_ other: TextReach) {
        read.formUnion(other.read)
        arguments += other.arguments
    }

    /// Every parameter that reaches a text place: the least set the two clauses give. The walk visits each
    /// parameter once, so it ends even when screens show one another in a cycle.
    var reaching: Set<Parameter> {
        var givers: [Parameter: Set<Parameter>] = [:]
        for argument in arguments {
            givers[argument.target, default: []].formUnion(argument.gives)
        }
        var reached = read
        var pending = Array(read)
        while let next = pending.popLast() {
            for giver in givers[next] ?? [] where reached.insert(giver).inserted {
                pending.append(giver)
            }
        }
        return reached
    }

    /// N1208 at the value of each argument that can give words to a parameter that reaches a text place.
    func report(into findings: inout Findings) {
        let reached = reaching
        for argument in arguments where reached.contains(argument.target) {
            guard let words = argument.words else { continue }
            let target = argument.target
            findings.report(Diagnostic(
                .untranslatedWords, file: words.file, at: .span(words.span), rule: "8.7.1",
                message: "These words reach a text place through `\(target.name)` of `\(target.declaration)`, a "
                    + "`string` parameter, so no locale translates them. Choose the words in "
                    + "`\(target.declaration)`, with an enumeration parameter, or pass the value they are built "
                    + "from."))
        }
    }
}
