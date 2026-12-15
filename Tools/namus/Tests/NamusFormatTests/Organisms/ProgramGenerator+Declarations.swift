/// The file, its declarations and the members of their blocks (5.2 to 5.4, 5.10).
extension ProgramGenerator {
    /// What a member block belongs to, which decides the members it holds.
    enum Owner {
        case screen, component, model, prompt, app, package, gen
    }

    /// The kinds of member (5.4).
    enum MemberKind {
        case property, state, derived, source, event, action, handler, alert, region, preview, clause, example, says
        case promptText, gen, entry, rootView
    }

    /// The whole file: a header now and then, imports out of order, and declarations.
    mutating func file() -> [String] {
        var lines: [String] = []
        if chance(20) {
            lines += some(1...2) { $0.comment() }
            lines += chance(70) ? [""] : ["", ""]
        }
        let imports = items(0...3) { generator in
            let name = generator.identifier()
            let path = generator.importPath()
            return ["import \(name) \(path)"]
        }
        lines += imports.joined()
        if !imports.isEmpty, chance(60) { lines.append("") }
        let declarations = items(1...3, doc: true) { $0.declaration() }
        for (index, declaration) in declarations.enumerated() {
            if index > 0, chance(70) { lines.append("") }
            lines += declaration
        }
        return lines
    }

    /// A declaration of any kind (5.3).
    mutating func declaration() -> [String] {
        let visibility = chance(12) ? "public " : ""
        let (header, body) = switch number(0...2) {
        case 0: viewDeclaration()
        case 1: dataDeclaration()
        default: callableDeclaration()
        }
        return braced(visibility + header, body)
    }

    /// A screen or a component: its header and its members.
    private mutating func viewDeclaration() -> (String, [[String]]) {
        guard chance(50) else {
            let list = parameters(slots: false)
            let header = "screen \(typeName())\(list)"
            return (header, members(of: .screen))
        }
        let name = typeName()
        let generics = typeParameters()
        let list = parameters(slots: true)
        return ("component \(name)\(generics)\(list)", members(of: .component))
    }

    /// A model, a record, an enumeration, an app or a package: its header and its items.
    private mutating func dataDeclaration() -> (String, [[String]]) {
        switch number(0...4) {
        case 0: return ("model \(typeName())", members(of: .model))
        case 1:
            let header = "type \(typeName())\(typeParameters())"
            return (header, items(0...4, doc: true) { generator in
                let field = generator.identifier()
                return Self.lines("\(field): \(generator.typeSpec())")
            })
        case 2:
            let header = "enum \(typeName())\(typeParameters())"
            return (header, items(0...4, doc: true) { $0.enumCase() })
        case 3: return ("app \(typeName())", members(of: .app))
        default: return ("package \(stringLiteral())", members(of: .package))
        }
    }

    /// A function, a prompt, an endpoint or a test: its header and its items.
    private mutating func callableDeclaration() -> (String, [[String]]) {
        if chance(25) { return ("test \(stringLiteral())", statements(.test)) }
        let keyword = pick(["func", "func", "prompt", "endpoint"])
        let name = identifier()
        let generics = keyword == "func" ? typeParameters() : ""
        let list = parameters(slots: false)
        let header = "\(keyword) \(name)\(generics)\(list) -> \(typeSpec())"
        switch keyword {
        case "func": return (header, functionItems())
        case "prompt": return (header, members(of: .prompt))
        default: return (header, properties())
        }
    }

    /// An enumeration's case, with fields now and then.
    mutating func enumCase() -> [String] {
        let name = identifier()
        guard chance(40) else { return ["case \(name)"] }
        let fields = some(1...2) { generator in
            let field = generator.identifier()
            return "\(field): \(generator.typeSpec())"
        }
        return Self.lines("case \(name)" + bracketList("(", fields, ")"))
    }

    // MARK: - Members

    /// The members of a block that belongs to `owner`, in no particular order: the canonical format orders them
    /// (6.7).
    mutating func members(of owner: Owner) -> [[String]] {
        guard depth > 0 else { return [] }
        return inBlock { generator in
            let count = generator.number(0...6)
            var members: [[String]] = []
            for _ in 0..<count {
                let kind = generator.pick(Self.memberKinds(of: owner))
                // A doc comment documents a member, but not a root view, which is a statement (6.8).
                let before = generator.leading(doc: kind != .rootView)
                let member = generator.member(kind, of: owner)
                members.append(before + generator.trailing(member))
            }
            return members
        }
    }

    /// The kinds of member a block that belongs to `owner` holds.
    static func memberKinds(of owner: Owner) -> [MemberKind] {
        switch owner {
        case .screen:
            [.property, .property, .state, .derived, .source, .event, .action, .handler, .alert, .region, .region,
             .rootView, .rootView, .preview, .clause, .entry]
        case .component:
            [.property, .state, .derived, .clause, .example, .says, .gen, .action, .handler, .event, .rootView,
             .rootView, .preview]
        case .model: [.property, .state, .derived, .source, .action, .handler, .event]
        case .prompt: [.example, .promptText, .promptText, .clause, .says]
        case .app: [.property, .property, .clause, .state, .entry]
        case .package: [.property, .entry]
        case .gen: [.property, .state, .rootView, .action, .region]
        }
    }

    /// A member of `kind`.
    mutating func member(_ kind: MemberKind, of owner: Owner) -> [String] {
        switch kind {
        case .action, .handler, .alert, .region, .preview, .example, .gen, .entry: blockMember(kind)
        case .rootView: statement(.view)
        case .clause: clause(limitsOnly: owner == .prompt && chance(70))
        default: Self.lines(lineMember(kind))
        }
    }

    /// A member with no block: on one line, or over a few when a list in it breaks or it holds a block string.
    private mutating func lineMember(_ kind: MemberKind) -> String {
        switch kind {
        case .state:
            let persist = chance(20) ? "persist " : ""
            let name = identifier()
            let type = typeSpec()
            return "\(persist)state \(name): \(type) = \(expression())"
        case .derived:
            let name = identifier()
            let type = typeSpec()
            return "derived \(name): \(type) = \(expression())"
        case .source:
            // A source's type may be left out (5.4).
            let name = identifier()
            let type = chance(50) ? ": " + typeSpec() : ""
            return "source \(name)\(type) = \(expression())"
        case .event:
            let name = identifier()
            return "event \(name)\(parameters(slots: false))"
        case .says: return "says \(textLiteral())"
        case .promptText: return "\(pick(["instructions", "asks"])) \(textLiteral())"
        default: return property()
        }
    }

    /// A member with a block.
    private mutating func blockMember(_ kind: MemberKind) -> [String] {
        let header: String
        let body: [[String]]
        switch kind {
        case .action:
            let name = identifier()
            header = "action \(name)\(parameters(slots: false))"
            body = statements(.action)
        case .handler: return handler()
        case .alert:
            header = "alert \(identifier())"
            body = alertItems()
        case .region, .preview:
            header = kind == .region ? pick(["toolbar", "bottom"]) : "preview \(stringLiteral())"
            body = statements(.view)
        case .example: return example()
        case .gen:
            header = "gen \(genHash())"
            body = members(of: .gen)
        default:
            let word = pick(["backend", "deepLink", "color", "font", "channel"])
            header = "\(word) \(chance(50) ? identifier() : stringLiteral())"
            body = properties()
        }
        return braced(header, body)
    }

    /// A property, whose value is an expression or now and then a binding.
    mutating func property() -> String {
        let name = identifier()
        guard !chance(10) else { return "\(name): $\(namePath())" }
        return "\(name): \(expression())"
    }

    /// The properties of an entry or an endpoint.
    mutating func properties() -> [[String]] {
        items(0...4) { Self.lines($0.property()) }
    }

    /// An `on` handler, with its block on its own line or, now and then, inline.
    mutating func handler() -> [String] {
        let name = pick(["tap", "refresh", "appear", "change", "submit"])
        let names = chance(20) ? some(1...2) { $0.identifier() } : []
        let payload = names.isEmpty ? "" : oneLineList("(", names, ")")
        let header = "on \(name)\(payload)"
        if chance(40) {
            let statement = simpleStatement()
            return Self.lines(header + " { " + statement + " }")
        }
        let body = statements(.action)
        return braced(header, body)
    }

    /// An alert's properties and buttons, in no particular order.
    mutating func alertItems() -> [[String]] {
        items(0...4) { generator in
            guard generator.chance(50) else { return Self.lines(generator.property()) }
            var header = "button \(generator.stringLiteral())"
            if generator.chance(40) { header += " role .\(generator.pick(["cancel", "destructive"]))" }
            switch generator.number(0...2) {
            case 0: return [header]
            case 1:
                let statement = generator.simpleStatement()
                return Self.lines(header + " { " + statement + " }")
            default:
                let body = generator.statements(.action)
                return generator.braced(header, body)
            }
        }
    }

    /// An example: `given` and `expect` lines in no particular order.
    mutating func example() -> [String] {
        let header = "example \(stringLiteral())"
        let body = items(0...3) { generator in
            guard generator.chance(50) else {
                return Self.lines("expect " + generator.some(1...2) { $0.phrase() }.joined(separator: ", "))
            }
            let arguments = generator.some(1...2) { generator in
                let name = generator.identifier()
                return "\(name): \(generator.argumentValue())"
            }
            return Self.lines("given " + arguments.joined(separator: ", "))
        }
        return braced(header, body)
    }

    /// A clause: names or phrases after its keyword, now and then broken after a comma, with a comment there.
    mutating func clause(limitsOnly: Bool) -> [String] {
        let keyword = limitsOnly ? "limits" : pick(["uses", "may", "must", "never", "needs", "limits"])
        let elements = some(1...3) { generator in
            switch keyword {
            case "uses":
                let qualifier = generator.chance(30) ? generator.identifier() + "." : ""
                return qualifier + (generator.chance(60) ? generator.typeName() : generator.identifier())
            case "may", "needs": return generator.namePath()
            default: return generator.phrase()
            }
        }
        var text = keyword + " " + elements[0]
        for element in elements.dropFirst() {
            switch number(0...9) {
            case 0:
                let note = comment()
                text += ", " + note + "\n  " + element
            case 1: text += ",\n  " + element
            default: text += ", " + element
            }
        }
        return Self.lines(text)
    }

    /// A phrase: a check word and its operands, none of which a postfix operation could go on from (A21). A
    /// comparison operator is followed by an operand, as in `length <= 280`: no NEWLINE follows an operator (4.7), so
    /// a phrase that ends with one could only stand last in its block, which 6.7's order doesn't keep.
    mutating func phrase() -> String {
        var parts = [pick(["contain", "shows", "length", "tap", "advance", "render", "scroll", "time", "tokens"])]
        for _ in 0..<number(0...3) {
            switch number(0...6) {
            case 0: parts.append(pick(["==", "!=", "<", "<=", ">", ">="]))
            case 1: parts.append(stringLiteral())
            case 2: parts.append(integer())
            case 3: parts.append(duration())
            case 4: parts.append(typeName())
            default: parts.append(identifier())
            }
        }
        if ["==", "!=", "<", "<=", ">", ">="].contains(parts[parts.count - 1]) { parts.append(integer()) }
        return parts.joined(separator: " ")
    }

    /// A string or, now and then, a block string.
    mutating func textLiteral() -> String {
        chance(35) ? blockStringLiteral() : stringLiteral()
    }
}
