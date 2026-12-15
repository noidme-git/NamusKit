import NamusSyntax

/// Collects what a project declares into its scope (spec 8.4.1), and applies the rules of 8.3 about declarations:
/// one name, one declaration (N0318); one file per id (N0318); names the language keeps (N0319).
///
/// A declaration in a file with a reading error is collected too, so a name it declares is no unknown name
/// elsewhere; only the rules skip such a file.
enum Declarations {
    /// The lower names the language keeps (8.3): the roots and the effect areas of 8.4.1.
    static let keptNames: Set<String> = Root.names.union(BuiltInEffect.areas)

    /// Collects `project`'s declarations, with `vocabulary`'s TypeNames taken first.
    static func collect(
        _ project: ReadProject, vocabulary: Vocabulary, into findings: inout Findings
    ) -> ProjectScope {
        var collector = Collector(taken: vocabulary.typeNames, kept: keptNames.union(vocabulary.capabilityFirstNames))
        for tree in project.sources {
            collector.add(tree, into: &findings)
        }
        return collector.scope
    }

    /// The id of a declaration named by a TypeName (9.1): the name with its first letter made lower case.
    static func id(of name: String) -> String {
        name.prefix(1).lowercased() + name.dropFirst()
    }

    /// The scope as the files are added, in code point order of their paths, so the second of two is reported.
    private struct Collector {
        var scope = ProjectScope()
        /// The TypeNames declared so far, the vocabulary's first.
        var taken: Set<String>
        /// The lower names a library file can't have.
        let kept: Set<String>
        /// The ids of the screens and of the components so far, in lower case, each to its name.
        var ids: [DeclarationKind: [String: String]] = [:]
        /// The ids of the data files so far, in lower case, each to the path of the file that writes it: a library
        /// file's, and a declaration file's with own types (9.5.4).
        var dataIDs: [String: String] = [:]

        mutating func add(_ tree: SyntaxTree, into findings: inout Findings) {
            let declarations = tree.root.declarations
            let name = SourceFileName(path: tree.source.path)
            var members: [String: Declared] = [:]
            let fileKind = FileKind(name: name.fileName, kinds: declarations.compactMap { DeclarationKind($0.kind) })
            var drawn: Declared?
            var firstOwnType: Token?
            for node in declarations {
                guard let kind = DeclarationKind(node.kind), let token = node.declaredName(in: tree) else { continue }
                let declared = Declared(kind: kind, name: tree.text(token), node: node, tree: tree)
                switch kind {
                case .screen, .component, .record, .enumeration:
                    let isFirst = !taken.contains(declared.name)
                    declareType(declared, at: token, into: &findings)
                    if kind == .screen || kind == .component { drawn = drawn ?? declared }
                    if fileKind == .declaration, kind == .record || kind == .enumeration {
                        addOwnType(declared, isFirst: isFirst)
                        firstOwnType = firstOwnType ?? token
                    }
                case .endpoint, .function: declareMember(declared, at: token, in: &members, into: &findings)
                case .app: scope.app = scope.app ?? declared
                default: break
                }
            }
            if fileKind == .library {
                addLibrary(String(name.base), tree, members, into: &findings)
            } else if let drawn, let firstOwnType {
                addOwnTypes(of: drawn, at: firstOwnType, into: &findings)
            }
        }

        /// Records `declared` as an own type of its file (8.4.1): the first declaration of its name, or one that
        /// declares another file's own type again (N0318), which its own file still sees.
        private mutating func addOwnType(_ declared: Declared, isFirst: Bool) {
            if isFirst {
                scope.ownTypes[declared.name] = [declared.file]
            } else {
                scope.ownTypes[declared.name]?.insert(declared.file)
            }
        }

        /// A declaration file's own types write a data file with the id of its screen or component (9.5.4), which
        /// no other data file has: N0318 at its first own type's name when one does.
        private mutating func addOwnTypes(of drawn: Declared, at first: Token, into findings: inout Findings) {
            let id = Declarations.id(of: drawn.name)
            if let other = dataIDs[id.lowercased()] {
                findings.report(duplicate(drawn.tree, first, "The own types of `\(drawn.name)` write the data file "
                    + "`\(id)`, and `\(other)` writes one with the same id when letter case is ignored. Rename one, "
                    + "or move the types into a library file."))
                return
            }
            dataIDs[id.lowercased()] = drawn.file
        }

        /// One name, one declaration, and one file per id, for a screen, a component, a record or an enumeration.
        private mutating func declareType(_ declared: Declared, at token: Token, into findings: inout Findings) {
            guard !taken.contains(declared.name) else {
                findings.report(duplicate(declared.tree, token, "`\(declared.name)` is declared already: a TypeName "
                    + "names one screen, component, record or enumeration, or one name of the vocabulary."))
                return
            }
            taken.insert(declared.name)
            scope.types[declared.name] = declared
            guard declared.kind == .screen || declared.kind == .component else { return }
            let id = Declarations.id(of: declared.name).lowercased()
            if let first = ids[declared.kind, default: [:]][id] {
                findings.report(duplicate(declared.tree, token, "Its id differs from `\(first)`'s only in letter "
                    + "case, and the two would write one file of the bundle. Rename one."))
            } else {
                ids[declared.kind, default: [:]][id] = declared.name
            }
        }

        /// One lower name, one declaration, in a library file.
        private func declareMember(
            _ declared: Declared, at token: Token, in members: inout [String: Declared], into findings: inout Findings
        ) {
            guard members[declared.name] == nil else {
                findings.report(duplicate(declared.tree, token, "The file declares `\(declared.name)` already."))
                return
            }
            members[declared.name] = declared
        }

        /// A library file's base name isn't kept, and its id is its own.
        private mutating func addLibrary(
            _ base: String, _ tree: SyntaxTree, _ members: [String: Declared], into findings: inout Findings
        ) {
            if kept.contains(base) {
                findings.report(firstTokenError(tree, .reservedName, "`\(base)` is a name the language keeps for a "
                    + "root, an effect area or a capability. Rename the file."))
            }
            if let first = dataIDs[base.lowercased()] {
                findings.report(firstTokenError(tree, .duplicateName, "Its id is the same as `\(first)`'s when "
                    + "letter case is ignored, and the two would write one file of the bundle. Rename one."))
                return
            }
            dataIDs[base.lowercased()] = tree.source.path
            scope.libraries[base] = LibraryFile(base: base, tree: tree, members: members)
        }

        private func duplicate(_ tree: SyntaxTree, _ token: Token, _ message: String) -> Diagnostic {
            Diagnostic(.duplicateName, file: tree.source.path, at: .span(tree.span(token)), rule: "8.3",
                       found: tree.text(token), message: message)
        }

        private func firstTokenError(_ tree: SyntaxTree, _ code: DiagnosticCode, _ message: String) -> Diagnostic {
            let first = tree.lexed.tokens.first.map(tree.span) ?? tree.source.span(0..<0)
            return Diagnostic(code, file: tree.source.path, at: .span(first), rule: "8.3", message: message)
        }
    }
}
