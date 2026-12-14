extension SyntaxTree {
    /// The file's `return` statements as the conformance corpus outlines them (spec 12.1.1): one line each, in
    /// order, holding the statement's expression in prefix form, such as `(+ a (* b c))`.
    ///
    /// A block string is outlined as the string literal of its value; this writes each text segment's characters
    /// with the escapes of 6.9, and doesn't keep the form a joiner or a variation selector was written in, which
    /// is the formatter's to keep.
    var outline: String {
        let returns = nodes.indices
            .filter { nodes[$0].kind == .returnStatement }
            .sorted { nodes[$0].tokens.lowerBound < nodes[$1].tokens.lowerBound }
        return returns.compactMap { index in childNodes(of: index).first.map { outline(of: $0) + "\n" } }.joined()
    }

    /// The outline of the expression node at `index`.
    private func outline(of index: Int) -> String {
        let children = childNodes(of: index)
        let tokens = childTokens(of: index)
        switch nodes[index].kind {
        case .literalExpression:
            return tokens.first.map(outlineOfLiteral) ?? ""
        case .nameExpression, .bindingReference:
            return tokens.map(text).joined()
        case .parenthesizedExpression:
            return children.first.map { outline(of: $0) } ?? ""
        case .binaryExpression, .prefixExpression:
            let operands = children.map { outline(of: $0) }.joined(separator: " ")
            return "(\(tokens.first.map(text) ?? "") \(operands))"
        case .conditionalExpression:
            return "(?: \(children.map { outline(of: $0) }.joined(separator: " ")))"
        case .memberExpression:
            return "(. \(children.first.map { outline(of: $0) } ?? "") \(tokens.last.map(text) ?? ""))"
        case .indexExpression:
            return "([] \(children.map { outline(of: $0) }.joined(separator: " ")))"
        case .callExpression:
            return call("call", children)
        case .recordUpdateExpression:
            return call("with", children)
        case .implicitMemberExpression:
            let name = "." + (tokens.dropFirst().first.map(text) ?? "")
            guard let arguments = children.first else { return name }
            return "(call \(name)" + argumentOutlines(arguments) + ")"
        case .lambda:
            let names = tokens.filter { lexed.tokens[$0].kind == .name }.map(text)
            let body = children.first.map { outline(of: $0) } ?? ""
            let parameters = names.count == 1 ? names[0] : "(" + names.joined(separator: " ") + ")"
            return "(=> \(parameters) \(body))"
        case .listLiteral:
            return "(list" + children.map { " " + outline(of: $0) }.joined() + ")"
        case .mapLiteral:
            return "(map" + children.map { " " + outline(of: $0) }.joined() + ")"
        case .mapEntry:
            return "(entry \(children.map { outline(of: $0) }.joined(separator: " ")))"
        default:
            return "?"
        }
    }

    /// `(word callee arguments…)` for a call or a record update, whose last child is its arguments.
    private func call(_ word: String, _ children: [Int]) -> String {
        guard let callee = children.first, let arguments = children.last, callee != arguments else { return "?" }
        return "(\(word) \(outline(of: callee))" + argumentOutlines(arguments) + ")"
    }

    /// Each argument of an ``SyntaxKind/arguments`` node, with a space before it; a labelled one is `(: label v)`.
    private func argumentOutlines(_ arguments: Int) -> String {
        childNodes(of: arguments).map { argument in
            let value = childNodes(of: argument).first.map { outline(of: $0) } ?? ""
            let label = childTokens(of: argument).first.map(text)
            return " " + (label.map { "(: \($0) \(value))" } ?? value)
        }.joined()
    }

    /// A literal token as the outline writes it: as in the source, except a block string, which is the string
    /// literal of its value.
    private func outlineOfLiteral(_ index: Int) -> String {
        let token = lexed.tokens[index]
        guard token.kind == .blockStringLiteral,
              case .literal(_, let value) = StringLiteralReading.readBlockString(
                  in: source.bytes, at: token.range.lowerBound)
        else { return text(index) }
        return "\"" + value.parts.map { part in
            switch part {
            case .text(let text): Self.escaped(text)
            case .interpolation(let path, _): "{" + path + "}"
            }
        }.joined() + "\""
    }

    /// A text segment's characters, put in NFC, with the escapes 6.9 writes in a string.
    private static func escaped(_ text: String) -> String {
        let scalars = Normalization.nfc(text.unicodeScalars.map(\.value))
        return scalars.map { value -> String in
            switch value {
            case 0x22: return "\\\""
            case 0x5C: return "\\\\"
            case 0x7B: return "\\{"
            case 0x0A: return "\\n"
            case 0x09: return "\\t"
            case 0x0D: return "\\u{d}"
            default:
                let mayStand = !CharacterClasses.isForbidden(value)
                    && (!CharacterClasses.isDefaultIgnorable(value) || CharacterClasses.isAllowedRawInString(value))
                guard mayStand, let scalar = Unicode.Scalar(value) else {
                    return "\\u{" + String(value, radix: 16) + "}"
                }
                return String(scalar)
            }
        }.joined()
    }

    /// The indexes of the nodes that stand directly in the node at `index`.
    private func childNodes(of index: Int) -> [Int] {
        elements[nodes[index].children].compactMap { if case .node(let child) = $0 { child } else { nil } }
    }

    /// The indexes of the tokens that stand directly in the node at `index`, punctuators included.
    private func childTokens(of index: Int) -> [Int] {
        elements[nodes[index].children].compactMap { element -> Int? in
            guard case .token(let token) = element else { return nil }
            if case .punctuator = lexed.tokens[token].kind, nodes[index].kind != .binaryExpression,
               nodes[index].kind != .prefixExpression, nodes[index].kind != .bindingReference,
               nodes[index].kind != .implicitMemberExpression {
                return nil
            }
            return token
        }
    }

    /// The source text of the token at `index`.
    private func text(_ index: Int) -> String {
        String(decoding: source.bytes[lexed.tokens[index].range], as: UTF8.self)
    }
}
