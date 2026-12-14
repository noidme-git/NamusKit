extension Diagnostic {
    /// A run's diagnostics in the text form (spec 7.9), in the order of 7.4: one line each, then each related place
    /// on a line of its own, indented two spaces. Every line ends with a line feed; the text form shows no fix.
    ///
    /// A path, a message or a note may hold any character, but each line is shown as written: a control, a line
    /// end or a bidi character in it is written as its code point, as in `U+001B`.
    ///
    /// ```text
    /// screens/Product.nms:12:5: error N1036 missingLineBreak: Two members on one line. Put each on its own line.
    /// ```
    public static func text(of diagnostics: [Diagnostic]) -> String {
        diagnostics.sorted { $0.precedes($1) }.map(\.textLines).joined()
    }

    /// A run's diagnostics in the JSON form (spec 7.10): one object with one key, `diagnostics`, a list in the order
    /// of 7.4. Each item holds the fields of 7.1 that are present, in that table's order; an empty list is left out.
    public static func json(of diagnostics: [Diagnostic]) -> String {
        let objects = diagnostics.sorted { $0.precedes($1) }.map { $0.jsonObject(indent: "    ") }
        guard !objects.isEmpty else { return "{\n  \"diagnostics\": []\n}\n" }
        return "{\n  \"diagnostics\": [\n" + objects.joined(separator: ",\n") + "\n  ]\n}\n"
    }

    /// The diagnostic's lines in the text form.
    private var textLines: String {
        let lines = ["\(Self.written(file, location)): \(severity.rawValue) \(code) \(code.name): \(message)"]
            + related.map { "  \(Self.written($0.file, $0.location)): note: \($0.note)" }
        return lines.map { CharacterClasses.shownOnOneLine($0) + "\n" }.joined()
    }

    /// A file and a location as the text form writes them: `file:line:column`, `file#pointer` or `file`.
    private static func written(_ file: String, _ location: Location?) -> String {
        switch location {
        case .span(let span)?: "\(file):\(span.line):\(span.column)"
        case .pointer(let pointer)?: "\(file)#\(pointer)"
        case nil: file
        }
    }

    /// The diagnostic as a JSON object, its braces at `indent` and its members two spaces in.
    private func jsonObject(indent: String) -> String {
        var members: [(key: String, value: String)] = [
            ("code", JSONText.string(code.description)),
            ("name", JSONText.string(code.name)),
            ("severity", JSONText.string(severity.rawValue)),
            ("file", JSONText.string(file))
        ]
        switch location {
        case .span(let span)?: members.append(("span", Self.json(span)))
        case .pointer(let pointer)?: members.append(("pointer", JSONText.string(pointer)))
        case nil: break
        }
        members.append(("rule", JSONText.string(rule)))
        if let found { members.append(("found", JSONText.string(found))) }
        if !candidates.isEmpty {
            members.append(("candidates", "[" + candidates.map(JSONText.string).joined(separator: ", ") + "]"))
        }
        if !related.isEmpty {
            let items = related.map { indent + "    " + Self.json($0) }.joined(separator: ",\n")
            members.append(("related", "[\n" + items + "\n" + indent + "  ]"))
        }
        if let fix {
            let edits = fix.edits.map { "{ \"span\": \(Self.json($0.span)), \"text\": \(JSONText.string($0.text)) }" }
            members.append(("fix", "{ \"edits\": [" + edits.joined(separator: ", ") + "] }"))
        }
        members.append(("message", JSONText.string(message)))
        let body = members.map { "\(indent)  \(JSONText.string($0.key)): \($0.value)" }.joined(separator: ",\n")
        return "\(indent){\n\(body)\n\(indent)}"
    }

    /// A span as a JSON object on one line.
    private static func json(_ span: SourceSpan) -> String {
        "{ \"start\": \(span.start), \"end\": \(span.end), \"line\": \(span.line), \"column\": \(span.column) }"
    }

    /// A related place as a JSON object on one line.
    private static func json(_ place: Related) -> String {
        let location = switch place.location {
        case .span(let span): "\"span\": \(json(span))"
        case .pointer(let pointer): "\"pointer\": \(JSONText.string(pointer))"
        }
        return "{ \"file\": \(JSONText.string(place.file)), \(location), \"note\": \(JSONText.string(place.note)) }"
    }
}
