import NamusSyntax

/// The structure checks of 5.2, 5.4 and 5.6, which a compiler applies after parsing (step 1 of 8.1): a file's
/// declarations fit its kind (N1045), its name fits them (N1046), its imports differ (N1047), each declaration
/// holds only the members it takes (N1048), and no view runs an action (N1053). One function per rule.
enum StructureChecks {
    /// Applies the checks to every source file of `project` that reads without error.
    static func check(_ project: ReadProject, into findings: inout Findings) {
        let readable = project.sources.filter { $0.firstError == nil }
        for tree in readable {
            let declarations = tree.root.declarations
            let name = SourceFileName(path: tree.source.path)
            let kind = FileKind(name: name.fileName, kinds: declarations.compactMap { DeclarationKind($0.kind) })
            fileKind(tree, kind, declarations, into: &findings)
            fileName(tree, name, kind, declarations, into: &findings)
            duplicateImports(tree, into: &findings)
            for declaration in declarations {
                members(of: declaration, in: tree, into: &findings)
                actionsInViews(of: declaration, in: tree, into: &findings)
            }
        }
        namesThatDifferOnlyInCase(readable, into: &findings)
    }

    /// N1053: each slot placement whose name is an action of its declaration, at the name (5.6). A view draws; an
    /// action runs from an event.
    private static func actionsInViews(of declaration: SyntaxNode, in tree: SyntaxTree, into findings: inout Findings) {
        let placements = ActionPlacements(of: declaration, in: tree)
        for placement in placements.all(in: declaration, of: tree) {
            guard let name = placement.ownTokens.first else { continue }
            findings.report(Diagnostic(
                .actionInView, file: tree.source.path, at: .span(tree.span(name)), rule: "5.6", found: tree.text(name),
                message: "`\(tree.text(name))` is an action, and an action runs from an event, not in a view. Write "
                    + "it in an `on` handler of the call: `on tap { \(tree.text(name))() }`."
            ))
        }
    }

    /// N1045: the first import or declaration that doesn't fit the file's kind.
    private static func fileKind(
        _ tree: SyntaxTree, _ kind: FileKind, _ declarations: [SyntaxNode], into findings: inout Findings
    ) {
        let misfit = kind.takesImports ? nil : tree.root.imports.first.map { $0.spanWithoutLineEnd(in: tree) }
        let first = declarations.first.flatMap { DeclarationKind($0.kind) }
        let declaration = declarations.enumerated().first { position, node in
            DeclarationKind(node.kind).map { !kind.fits($0, at: position, after: first) } ?? false
        }
        guard let span = misfit ?? declaration?.element.span else { return }
        findings.report(Diagnostic(
            .fileKind, file: tree.source.path, at: .span(span), rule: "5.2",
            message: "This doesn't fit the file's kind: " + Self.holds(kind)
        ))
    }

    /// What a file of `kind` holds, for a message.
    private static func holds(_ kind: FileKind) -> String {
        switch kind {
        case .app: "`app.nms` holds one `app` declaration and no import."
        case .package: "`package.nms` holds one `package` declaration and no import."
        case .test: "a test file holds imports and `test` declarations."
        case .declaration: "a file with a screen, a component or a prompt holds that one declaration first, and "
            + "after a screen or a component only its own `type` and `enum` declarations. Move this one to a file "
            + "of its own, or a library file."
        case .library: "a library file holds `type`, `enum`, `func`, `model` and `endpoint` declarations. Move "
            + "this one to a file of its own."
        }
    }

    /// N1046: a base name that isn't a Name, or doesn't fit the file's declaration.
    private static func fileName(
        _ tree: SyntaxTree, _ name: SourceFileName, _ kind: FileKind, _ declarations: [SyntaxNode],
        into findings: inout Findings
    ) {
        let problem: String? = if !SourceFileName.isName(name.base) {
            "A file's base name is a name of 1 to \(SourceFileName.longestName) ASCII letters and digits."
        } else if kind == .test, name.base == "app" || name.base == "package" {
            "The base names `app` and `package` belong to the manifests."
        } else if kind == .declaration, let declared = declarations.first(where: { node in
                      DeclarationKind(node.kind).map(FileKind.drawing.contains) == true
                  })?.declaredName(in: tree), tree.text(declared) != name.base {
            "A file with a screen, a component or a prompt is named for it: `\(tree.text(declared)).nms`."
        } else if kind == .library, !SourceFileName.isLowerName(name.base) {
            "A library file's base name starts with a lower case letter, such as `\(name.base.lowercased()).nms`."
        } else {
            nil
        }
        guard let problem else { return }
        findings.report(nameError(tree, problem))
    }

    /// N1046 about the file of `tree`, at its first token.
    private static func nameError(_ tree: SyntaxTree, _ message: String) -> Diagnostic {
        let first = tree.lexed.tokens.first.map(tree.span) ?? tree.source.span(0..<0)
        return Diagnostic(.fileName, file: tree.source.path, at: .span(first), rule: "5.2", message: message)
    }

    /// N1046: of two files in one folder whose names differ only in letter case, the second in code point order.
    /// The folder is the one written: two folders whose names differ only in case are two folders, and 8.3's rule
    /// of one file per id refuses what of theirs would write one file of the bundle.
    private static func namesThatDifferOnlyInCase(_ trees: [SyntaxTree], into findings: inout Findings) {
        var seen: [String: String] = [:]
        for tree in trees {
            let name = SourceFileName(path: tree.source.path)
            let key = name.folder + "/" + name.fileName.lowercased()
            if let first = seen[key] {
                findings.report(nameError(tree, "Its name differs from `\(first)` only in letter case, and common "
                    + "file systems keep the two as one file. Rename one."))
            } else {
                seen[key] = tree.source.path
            }
        }
    }

    /// N1047: an import whose name or path an earlier import of the file has.
    private static func duplicateImports(_ tree: SyntaxTree, into findings: inout Findings) {
        var names: Set<String> = []
        var paths: Set<String> = []
        for node in tree.root.imports {
            let own = node.ownTokens.filter { $0.kind != .newline }
            guard own.count == 3 else { continue }
            let name = tree.text(own[1])
            let path = tree.value(ofString: own[2])?.plainText ?? tree.text(own[2])
            if names.contains(name) || paths.contains(path) {
                findings.report(Diagnostic(
                    .duplicateImport, file: tree.source.path, at: .span(node.spanWithoutLineEnd(in: tree)),
                    rule: "5.2", message: "An earlier import has the same name or path. Remove one."
                ))
            }
            names.insert(name)
            paths.insert(path)
        }
    }

    /// N1048: `public` where it can't stand, and each member the declaration doesn't take, or takes fewer of.
    private static func members(of declaration: SyntaxNode, in tree: SyntaxTree, into findings: inout Findings) {
        guard let kind = DeclarationKind(declaration.kind) else { return }
        if [.app, .package, .test].contains(kind), let word = declaration.publicWord(in: tree) {
            findings.report(notAllowed(tree, tree.span(word), "`public` doesn't stand before `app`, `package` or "
                + "`test`."))
        }
        guard let block = declaration.node(.memberBlock) ?? declaration.node(.functionBlock) else { return }
        var counts: [MemberKind: Int] = [:]
        for (member, inGenRegion) in members(in: block) {
            guard let memberKind = MemberTable.kind(of: member, in: tree),
                  let row = MemberTable.rows[memberKind] else { continue }
            counts[memberKind, default: 0] += 1
            let message: String? = if !row.takenBy.contains(kind) {
                "This declaration doesn't take this member (5.4)."
            } else if row.atMostOne, counts[memberKind, default: 0] > 1 {
                "This declaration takes one of this member, and has it already (5.4)."
            } else if inGenRegion, MemberTable.keptOutOfGenRegions.contains(memberKind) {
                "A `gen` region doesn't hold this member: a person writes it, outside the region (5.4)."
            } else {
                nil
            }
            guard let message, let first = member.tokens.first else { continue }
            findings.report(notAllowed(tree, tree.span(first), message))
        }
    }

    /// The members of a member block or a function block, with those of its `gen` regions, each with whether it
    /// stands in a `gen` region.
    private static func members(in block: SyntaxNode) -> [(SyntaxNode, Bool)] {
        block.nodes.flatMap { member -> [(SyntaxNode, Bool)] in
            guard member.kind == .genRegion,
                  let inner = member.node(.memberBlock) ?? member.node(.functionBlock) else { return [(member, false)] }
            return [(member, false)] + inner.nodes.map { ($0, true) }
        }
    }

    private static func notAllowed(_ tree: SyntaxTree, _ span: SourceSpan, _ message: String) -> Diagnostic {
        Diagnostic(.notAllowedHere, file: tree.source.path, at: .span(span), rule: "5.4", message: message)
    }
}
