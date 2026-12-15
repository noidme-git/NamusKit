import NamusSyntax

/// No credential in a string, in the source (spec 8.7.4), an error of step 3: each string literal of a readable file,
/// in a text place or not, but a key of a map literal, is read piece by piece with LooksLikeCredential
/// (``CredentialTest``), and one with a piece that looks like a credential is N0116 at the literal. The test is
/// applied inside the constructs of chapter 10 too (10.1).
enum CredentialCheck {
    /// The URL places (8.7.4): the property of each kind of entry or declaration whose value's path is cut at `/`.
    private static let urlProperties: [String: String] = ["backend": "baseURL", "link": "url", "endpoint": "path"]

    /// Reports N0116 at each string literal of `project`'s readable files that holds a credential.
    static func check(_ project: ReadProject, into findings: inout Findings) {
        for tree in project.sources where tree.firstError == nil {
            var pending = [tree.root]
            while let node = pending.popLast() {
                pending += node.nodes
                for token in node.ownTokens where token.kind == .stringLiteral || token.kind == .blockStringLiteral {
                    guard !isMapKey(node), let value = tree.value(ofString: token),
                          pieces(of: value, cutAtSlash: isURLPlace(node, in: tree)).contains(where: {
                              CredentialTest.looksLikeCredential($0)
                          }) else { continue }
                    findings.report(Diagnostic(
                        .looksLikeSecret, file: tree.source.path, at: .span(tree.span(token)), rule: "8.7.4",
                        message: "This string looks like a credential. Keep secrets out of the source: the app's "
                            + "Swift gives a backend its credentials."
                    ))
                }
            }
        }
    }

    /// The pieces of a literal's value: its text runs, the text between two neighbouring interpolations or ends of
    /// its value, each cut at each `/` in a URL place.
    private static func pieces(of value: StringLiteralValue, cutAtSlash: Bool) -> [String] {
        var runs: [String] = [""]
        for part in value.parts {
            switch part {
            case .text(let text): runs[runs.count - 1] += text
            case .interpolation: runs.append("")
            }
        }
        guard cutAtSlash else { return runs }
        return runs.flatMap { $0.split(separator: "/", omittingEmptySubsequences: false).map(String.init) }
    }

    /// Whether the literal of `node` is a key of a map literal, which lowers to the name of a member (9.5).
    private static func isMapKey(_ node: SyntaxNode) -> Bool {
        guard let entry = node.parent, entry.kind == .mapEntry, let key = entry.nodes.first else { return false }
        return key.index == node.index
    }

    /// Whether the literal of `node` stands in a URL place: a backend's `baseURL`, a link's `url`, an endpoint's
    /// `path`, or a deep link's pattern.
    private static func isURLPlace(_ node: SyntaxNode, in tree: SyntaxTree) -> Bool {
        if node.kind == .entry { return node.ownTokens.first.map(tree.text) == "deepLink" }
        guard let property = node.parent, property.kind == .property,
              let name = property.ownTokens.first.map(tree.text),
              let owner = property.parent?.parent else { return false }
        let kind = owner.kind == .endpointDeclaration ? "endpoint"
            : owner.kind == .entry ? owner.ownTokens.first.map(tree.text) : nil
        return kind.flatMap { urlProperties[$0] } == name
    }
}
