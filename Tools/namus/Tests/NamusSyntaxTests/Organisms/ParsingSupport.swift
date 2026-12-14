@testable import NamusSyntax

/// Reads `text` as the file at `path` into a tree.
func parsed(_ text: String, path: String = "Test.nms") -> SyntaxTree {
    Parser.parse(SourceFile(path: path, text: text))
}

/// The first error of `text`, written `N1030@31..<38` from its code and span, or nil when it reads.
func firstSyntaxError(_ text: String, path: String = "Test.nms") -> String? {
    parsed(text, path: path).firstError.map(written)
}

/// A node's kind and the kinds of the nodes under it, as `kind(child child(grandchild))`; tokens are left out.
func shape(_ node: SyntaxNode) -> String {
    let children = node.children.compactMap { element -> String? in
        guard case .node(let child) = element else { return nil }
        return shape(child)
    }
    return children.isEmpty ? "\(node.kind)" : "\(node.kind)(\(children.joined(separator: " ")))"
}

/// The shape of the tree `text` reads into, from its root.
func shape(of text: String) -> String {
    shape(parsed(text).root)
}

/// A location as the corpus writes it: `start..<end at line:column`, `#pointer`, or `the whole file`.
func written(_ location: Diagnostic.Location?) -> String {
    switch location {
    case let .span(span)?: "\(span.start)..<\(span.end) at \(span.line):\(span.column)"
    case let .pointer(pointer)?: "#\(pointer)"
    case nil: "the whole file"
    }
}
