import NamusSyntax

/// Checks the bodies of one file's declarations (spec 8.4, 8.5): binds each name to what it names in the scopes of
/// 8.4.1, reports a name nothing declares as 8.4.3 says, and types each expression. One function per rule, in the
/// extensions by what they check: expressions, calls, statements and views, and declarations' members.
struct FileChecker {
    /// The tallest expression the check walks. A formula has at most 128 syntax nodes and nests at most 16 deep
    /// (11.10), so no expression of a valid project comes near this height; one that passes it is past a formula's
    /// limits whatever it holds, and is reported so (8.12) at its outermost node, without being walked.
    static let tallestExpression = 512

    /// What every body reads.
    let context: CheckContext
    /// The file.
    let tree: SyntaxTree
    /// What the check finds.
    var findings: Findings
    /// What the check found out, for lowering.
    var model: CheckedModel
    /// The height of each node of the file.
    let heights: NodeHeights
    /// The names of the declaration being checked (8.4.1): its parameters and its `state`, `source`, `action` and
    /// `alert` members, or in the manifest its states.
    var declaration: [String: Symbol] = [:]
    /// The kind of the declaration being checked.
    var declarationKind: DeclarationKind?
    /// The name of the declaration being checked, which the keys of its words begin with (8.7.3).
    var declarationName: String?
    /// Where the names that something reads are declared, by offset in this file, for 8.4.5.
    var reads: Set<Int> = []
    /// The bounds of each refined state of the declaration being checked (8.5.3).
    var stateBounds: [String: Bounds] = [:]
    /// What each action of the declaration being checked does, through the actions it runs (8.11.3).
    var actionFacts: [String: ActionFacts] = [:]
    /// Which actions of the declaration being checked a person's own action runs, and the capabilities used in
    /// them that need one (0.1 §8).
    var personsActions = PersonsActions()
    /// The capabilities the calls of the file use (0.1 §8), for the names of `needs` that nothing uses.
    var usedCapabilities: Set<String> = []
    /// What the expression being checked reads, joined: its sensitivity so far (8.6).
    var reading = Sensitivity.plain
    /// How many expressions enclose the one being checked, itself included: 1 for an expression that stands alone.
    var expressionDepth = 0
    /// What the sensitive decisions of the declaration being checked decide (8.6).
    var decisions = DecisionGraph()
    /// The sources of the declaration being checked whose requests may carry a sensitive value (8.6).
    var sensitiveRequests: Set<String> = []
    /// The slot placements of the declaration being checked that name its actions: N1053, which the structure
    /// checks report, and as if not there for every other rule (5.6).
    var actionPlacements = ActionPlacements.none
    /// What the components of the file hold, and the component calls its sensitive decisions draw (8.6).
    var components = ComponentDecisions()
    /// The bundled content the sources of the file read (8.8.5).
    var bundledReads: Set<EndpointSignature.Bundled> = []
    /// Where each string literal of the file that is words starts: the catalog carries words, so the IR's
    /// clean-text rule never sees them (11.7).
    var wordLiterals: Set<Int> = []
    /// The parameters the text places of the file read, and the arguments its declarations give to parameters of
    /// components and screens (8.7.1).
    var textReach = TextReach()

    /// A check of `tree`, which adds to `findings` and `model`.
    init(context: CheckContext, tree: SyntaxTree, findings: Findings, model: CheckedModel) {
        self.context = context
        self.tree = tree
        self.findings = findings
        self.model = model
        heights = NodeHeights(tree)
    }

    /// Checks every declaration of the file, then the strings it gives the IR as they are written.
    mutating func checkFile() {
        for node in tree.root.declarations {
            checkDeclaration(node)
        }
        reportTextTheIRRefuses()
    }

    // MARK: - Names

    /// What `name` names where `scope` is, from the innermost scope outwards (8.4.2), or nil when nothing does.
    mutating func lookup(_ name: String, in scope: LocalScope) -> Symbol? {
        guard let symbol = scope.lookup(name) ?? declaration[name] else { return nil }
        if let span = symbol.declaredAt { reads.insert(span.start) }
        return symbol
    }

    /// What `name` names in the scopes of the language, the vocabulary and the project (8.4.1), if anything.
    func global(_ name: String) -> Meaning? {
        if let namespace = namespace(name) { return .namespace(namespace) }
        return namedType(name).map(Meaning.typeName)
    }

    /// The effect area, capabilities' first name or library file that `name` is as the first name of a callee of
    /// two or more names (8.4.1). These are known by their place, before any name of a scope, so a state or a
    /// parameter with the same name hides nothing there. Nil for any other name, a root included.
    func knownByPlace(_ name: String) -> Namespace? {
        guard let namespace = namespace(name) else { return nil }
        if case .root = namespace { return nil }
        return namespace
    }

    /// The root, effect area, capabilities' first name or library file `name` is (8.4.1), if any.
    private func namespace(_ name: String) -> Namespace? {
        if let root = Root(rawValue: name) { return .root(root) }
        if BuiltInEffect.areas.contains(name) { return .effectArea(name) }
        if context.vocabulary.capabilityFirstNames.contains(name) { return .capabilities(name) }
        if context.scope.libraries[name] != nil { return .library(name) }
        return nil
    }

    /// What the TypeName `name` names (8.4.1), if anything.
    private func namedType(_ name: String) -> NamedType? {
        if let declared = context.scope.type(name, in: tree.source.path) {
            switch declared.kind {
            case .screen: return .screen(name)
            case .component: return .component(name)
            default: return .type(name)
            }
        }
        if context.vocabulary.atoms.contains(where: { $0.name == name }) { return .atom(name) }
        if context.vocabulary.nativeScreen(named: name) != nil { return .nativeScreen(name) }
        if context.types.typeNames(in: tree.source.path).contains(name) { return .type(name) }
        return nil
    }

    /// The names whose values are visible where `scope` is (8.4.3): the parameters, states and sources, the local
    /// names, and the roots.
    func visibleValues(in scope: LocalScope) -> [String] {
        let members = declaration.values.filter { symbol in
            switch symbol.resolution {
            case .parameter, .state, .appState, .source: true
            default: false
            }
        }
        return members.map(\.name) + scope.names + Root.allCases.map(\.rawValue)
    }

    /// Adds `symbols` to a new innermost frame of `scope`: N1103 for one that hides a name visible there (8.4.4),
    /// and N0318 for one whose name an earlier one of the frame has.
    mutating func introducing(_ symbols: [Symbol], into scope: LocalScope) -> LocalScope {
        var seen: Set<String> = []
        for symbol in symbols {
            guard let span = symbol.declaredAt else { continue }
            if !seen.insert(symbol.name).inserted {
                report(.duplicateName, at: span, rule: "8.4.4", found: symbol.name,
                       "The scope has `\(symbol.name)` already.")
            } else if let hidden = hidden(symbol.name, in: scope) {
                reportHiding(symbol.name, at: span, hidden)
            }
        }
        return scope.adding(symbols)
    }

    /// What `name` would hide where `scope` is (8.4.4), said for a message, with where this file declares it, or
    /// nil. The effect areas, the first names of capabilities and the library files are known by their place and
    /// are no names of a scope (8.4.1), so a name hides none of them.
    func hidden(_ name: String, in scope: LocalScope) -> (what: String, declaredAt: SourceSpan?)? {
        if let symbol = scope.lookup(name) ?? declaration[name] {
            return ("a name of an enclosing scope", symbol.declaredAt)
        }
        return Root(rawValue: name) == nil ? nil : ("the root `\(name)`", nil)
    }

    /// N1103 at `span`, the name `name` that hides `hidden`, with the hidden name as a related location when this
    /// file declares it (8.4.4).
    mutating func reportHiding(_ name: String, at span: SourceSpan, _ hidden: (what: String, declaredAt: SourceSpan?)) {
        let related = hidden.declaredAt.map { [Diagnostic.Related(file: tree.source.path, location: .span($0),
                                                                  note: "the name it hides")] } ?? []
        report(.shadowedName, at: span, rule: "8.4.4", found: name, related: related,
               "`\(name)` hides \(hidden.what), which is visible here. Choose another name.")
    }

    /// N1110 for each name of `symbols` that 8.4.5 says must be read and that nothing read. A name that an expression
    /// of `region`, its scope, reads is read, though an error stopped the check of that expression before the name.
    mutating func reportUnread(_ symbols: [Symbol], readIn region: [SyntaxNode]) {
        var mentioned: Set<String>?
        for symbol in symbols where symbol.mustBeRead {
            guard let span = symbol.declaredAt, !reads.contains(span.start) else { continue }
            let names = mentioned ?? Set(region.flatMap { pathsRead(in: $0) })
            mentioned = names
            guard !names.contains(symbol.name) else { continue }
            report(.unreadName, at: span, rule: "8.4.5", found: symbol.name,
                   "Nothing reads `\(symbol.name)`. Leave the name out.")
        }
    }

    // MARK: - Reporting

    /// Reports `code` at `span` of this file.
    mutating func report(
        _ code: DiagnosticCode, at span: SourceSpan, rule: String, found: String? = nil, candidates: [String] = [],
        related: [Diagnostic.Related] = [], step: Step = .source, _ message: String
    ) {
        findings.report(Diagnostic(code, file: tree.source.path, at: .span(span), rule: rule, found: found,
                                   candidates: candidates, related: related, message: message), at: step)
    }

    /// N0312 at `span` for the TypeName `name`, which names nothing this file sees (8.4.3). Another file's own type
    /// is no candidate, and the message names that file (8.4.1).
    mutating func reportUnknownType(_ name: String, at span: SourceSpan) {
        if let message = context.scope.ownTypeMessage(name, in: tree.source.path) {
            let candidates = Candidates(for: name, among: context.types.typeNames(in: tree.source.path))
            report(.unknownType, at: span, rule: "8.4.1", found: name, candidates: candidates.names, message)
            return
        }
        reportUnknown(.unknownType, name, at: span, among: context.types.typeNames(in: tree.source.path),
                      "where a type is written")
    }

    /// Reports a name nothing declares: `code` at `span`, with the candidates among `names` (7.5).
    mutating func reportUnknown(
        _ code: DiagnosticCode, _ name: String, at span: SourceSpan, rule: String = "8.4.3", among names: [String],
        _ what: String
    ) {
        let candidates = Candidates(for: name, among: names)
        report(code, at: span, rule: rule, found: name, candidates: candidates.names,
               candidates.message("Nothing is named `\(name)` \(what)."))
    }

    /// Reports N1901 for `construct` at `span`.
    mutating func reportLater(_ construct: String, at span: SourceSpan) {
        findings.report(LaterConstructs.diagnostic(tree, span, construct))
    }

    /// The span of `token`.
    func span(_ token: Token) -> SourceSpan { tree.span(token) }

    /// The text of `token`.
    func text(_ token: Token) -> String { tree.text(token) }
}

/// What an expression gives (spec 8.5): a value, or a name that is no value, which a path or a call continues.
enum Meaning: Sendable {
    /// A value.
    case value(Typed)
    /// A root, an effect area, a capability's first name or a library file, which a path continues; or the effect
    /// or the endpoint a path of them names, which a call continues.
    case namespace(Namespace)
    /// A TypeName: a screen, a native screen, a component, an atom, or a record or enumeration type.
    case typeName(NamedType)
}

/// A value's type, and what the rules of 8.5 need to know about it.
struct Typed: Sendable {
    /// Which literal a value is, for the literals that adapt (8.5.4).
    enum Literal: Sendable {
        case integer
        case decimal
        /// A string literal with no interpolation, and its value.
        case string(String)
        /// A list literal.
        case list
    }

    /// The type; nil for `null`, which any optional type accepts.
    var type: StaticType?
    /// Whether it is a constant (8.5.7).
    var isConstant = false
    /// The literal it is, if it is one that adapts.
    var literal: Literal?
    /// The name or path it reads, such as `name` or `order.note`, for narrowing (8.5.8).
    var path: String?
    /// The words it lowers to, when it is a string literal in a text place (8.7.3).
    var words: Words?
    /// The source whose value it is, if it is one: such a value has the fields of a source (8.4.2).
    var source: String?
    /// What it resolves to when it is a name or a path (9.2), which the model keeps at its node.
    var resolution: Resolution?
    /// What makes it sensitive (8.6): what it reads, joined.
    var sensitivity = Sensitivity.plain

    /// A value of `type`, which resolves to `resolution` when it is a name or a path.
    init(
        _ type: StaticType?, constant: Bool = false, literal: Literal? = nil, path: String? = nil,
        resolution: Resolution? = nil
    ) {
        self.type = type
        isConstant = constant
        self.literal = literal
        self.path = path
        self.resolution = resolution
    }

    /// `null`.
    static let null = Typed(nil, constant: true)
}
