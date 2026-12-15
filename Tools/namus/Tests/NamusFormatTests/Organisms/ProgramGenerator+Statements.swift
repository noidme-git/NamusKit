/// Statements in the four contexts, views and their call blocks, and the items of a function (5.6 to 5.8, 5.10).
extension ProgramGenerator {
    /// The contexts that decide what a statement may be (5.1).
    enum Context {
        case view, action, function, test
    }

    /// The statements of a block in `context`.
    mutating func statements(_ context: Context) -> [[String]] {
        guard depth > 0 else { return [] }
        return inBlock { $0.items(0...4) { $0.statement(context) } }
    }

    /// A statement in `context`: one with no block once blocks may nest no deeper.
    mutating func statement(_ context: Context) -> [String] {
        guard depth > 0 else {
            switch context {
            case .view: return Self.lines(pick(Self.views) + arguments())
            case .action: return Self.lines(simpleStatement())
            case .function: return Self.lines("return \(expression())")
            case .test: return Self.lines(phrase())
            }
        }
        return switch context {
        case .view: viewStatement()
        case .action: actionStatement()
        case .function: functionStatement()
        case .test: testStatement()
        }
    }

    // MARK: - Views

    /// A view statement: a view call most often, a slot placement, or `if`, `for` or `match` (5.6).
    mutating func viewStatement() -> [String] {
        switch number(0...9) {
        case 0:
            let name = pick(Self.slotNames)
            return Self.lines(name + (chance(40) ? arguments() : ""))
        case 1: return ifStatement(.view)
        case 2: return forStatement(.view)
        case 3: return matchStatement(.view)
        default: return viewCall()
        }
    }

    /// A view call: a callee, arguments, a call block now and then, written with `()` before it at times, and
    /// modifiers in no particular order, on its lines or below them.
    mutating func viewCall() -> [String] {
        let callee = (chance(15) ? identifier() + "." : "") + pick(Self.views)
        let block: [[String]]? = depth > 0 && chance(40) ? callItems() : nil
        // A call with no block has arguments, `()` at least (N1043).
        let argumentText: String
        if block != nil {
            argumentText = chance(30) ? "()" : chance(50) ? arguments() : ""
        } else {
            argumentText = arguments()
        }
        var lines: [String]
        if let block {
            lines = braced(callee + argumentText, block)
        } else {
            lines = Self.lines(callee + argumentText)
        }
        var lineHasComment = false
        if chance(10) {
            // A comment after the call, with its modifiers below it (6.8 rule 5).
            lines[lines.count - 1] += " " + comment()
            lineHasComment = true
        }
        for _ in 0..<number(0...3) {
            let name = pick(["padding", "bold", "font", "foreground", "a11y", "frame", "lineLimit", "opacity"])
            let modifier = ".\(name)\(arguments())"
            if !lineHasComment, chance(30) {
                let shifted = Self.lines(modifier)
                lines[lines.count - 1] += shifted[0]
                lines += shifted.dropFirst()
                continue
            }
            if chance(10) { lines += ["  " + comment()] }
            if chance(4) { lines.append("") }
            lines += Self.indented(Self.lines(modifier))
            lineHasComment = chance(15)
            if lineHasComment { lines[lines.count - 1] += " " + comment() }
        }
        return lines
    }

    /// The items of a call's block in no particular order: view statements, slot fills and `on` handlers (6.6).
    mutating func callItems() -> [[String]] {
        inBlock { generator in
            generator.items(0...4) { generator in
                switch generator.number(0...5) {
                case 0:
                    let name = generator.pick(Self.slotNames)
                    let payload = generator.chance(30) ? "(\(generator.identifier()))" : ""
                    let body = generator.statements(.view)
                    return generator.braced("slot \(name)\(payload)", body)
                case 1: return generator.handler()
                default: return generator.viewStatement()
                }
            }
        }
    }

    // MARK: - Actions, functions and tests

    /// An action statement (5.7).
    mutating func actionStatement() -> [String] {
        switch number(0...11) {
        case 0:
            let name = identifier()
            let type = chance(30) ? ": " + typeSpec() : ""
            return Self.lines("let \(name)\(type) = \(value())")
        case 1: return ifStatement(.action)
        case 2: return forStatement(.action)
        case 3: return matchStatement(.action)
        case 4: return doStatement()
        case 5: return ["return"]
        default: return Self.lines(simpleStatement())
        }
    }

    /// An action statement with no block: an effect call, an assignment or a call.
    mutating func simpleStatement() -> String {
        switch number(0...4) {
        case 0: return effectCall()
        case 1, 2:
            let target = namePath()
            return "\(target) = \(value())"
        default:
            let callee = namePath()
            return callee + arguments()
        }
    }

    /// An effect call or an expression: what an assignment or a `let` in an action takes.
    mutating func value() -> String {
        chance(30) ? effectCall() : expression()
    }

    /// An effect call: `try`, `try?` or `await` before a call (5.7).
    mutating func effectCall() -> String {
        let marker = pick(["try await ", "try? await ", "try ", "try? ", "await "])
        let callee = namePath()
        return marker + callee + arguments()
    }

    /// `do`, `catch` and now and then `finally`.
    mutating func doStatement() -> [String] {
        let body = statements(.action)
        var lines = braced("do", body)
        let caught = chance(40) ? identifier() : ""
        let handler = statements(.action)
        lines = Self.chained(lines, "catch", braced(caught, handler))
        if chance(40) {
            let last = statements(.action)
            lines = Self.chained(lines, "finally", braced("", last))
        }
        return lines
    }

    /// A function statement (5.8).
    mutating func functionStatement() -> [String] {
        switch number(0...6) {
        case 0, 1:
            let name = identifier()
            let type = chance(30) ? ": " + typeSpec() : ""
            return Self.lines("let \(name)\(type) = \(expression())")
        case 2: return ifStatement(.function)
        case 3: return forStatement(.function)
        case 4: return matchStatement(.function)
        default: return Self.lines("return \(expression())")
        }
    }

    /// A function's items in no particular order: statements, clauses, examples, `says` and `gen` (5.3).
    mutating func functionItems() -> [[String]] {
        guard depth > 0 else { return [] }
        return inBlock { generator in
            generator.items(0...5) { generator in
                switch generator.number(0...9) {
                case 0: return generator.clause(limitsOnly: false)
                case 1: return generator.example()
                case 2: return Self.lines("says \(generator.textLiteral())")
                case 3:
                    let header = "gen \(generator.genHash())"
                    let body = generator.statements(.function)
                    return generator.braced(header, body)
                default: return generator.functionStatement()
                }
            }
        }
    }

    /// A test statement: a `let`, an expectation or a step (5.10).
    mutating func testStatement() -> [String] {
        switch number(0...3) {
        case 0:
            let name = identifier()
            return Self.lines("let \(name) = \(expression())")
        case 1: return Self.lines("expect " + some(1...2) { $0.phrase() }.joined(separator: ", "))
        default: return Self.lines(phrase())
        }
    }

    // MARK: - Control flow

    /// `if`, with `else if` and `else` now and then.
    mutating func ifStatement(_ context: Context) -> [String] {
        let condition = expression()
        let body = statements(context)
        var lines = braced("if \(condition)", body)
        while chance(30) {
            if chance(50) {
                let next = expression()
                let branch = statements(context)
                lines = Self.chained(lines, "else", braced("if \(next)", branch))
            } else {
                let branch = statements(context)
                return Self.chained(lines, "else", braced("", branch))
            }
        }
        return lines
    }

    /// `for`, with a `key` in a view.
    mutating func forStatement(_ context: Context) -> [String] {
        let names = identifier() + (chance(30) ? ", " + identifier() : "")
        let sequence = expression()
        let key = context == .view ? " key \(expression())" : ""
        let body = statements(context)
        return braced("for \(names) in \(sequence)\(key)", body)
    }

    /// `match` and its arms.
    mutating func matchStatement(_ context: Context) -> [String] {
        let subject = expression()
        let arms = inBlock { $0.items(1...3) { $0.arm(context) } }
        return braced("match \(subject)", arms)
    }

    /// A match arm: `{}`, one statement on its line, or statements below it (5.8, 6.6).
    mutating func arm(_ context: Context) -> [String] {
        let patterns = some(1...2) { generator in
            switch generator.number(0...4) {
            case 0: return "_"
            case 1:
                let names = generator.some(1...2) { $0.identifier() }
                let name = generator.pick(Self.caseNames)
                return "." + name + generator.oneLineList("(", names, ")")
            default: return "." + generator.pick(Self.caseNames)
            }
        }
        let head = "case \(patterns.joined(separator: ", ")) =>"
        switch number(0...3) {
        case 0: return [head + " {}"]
        case 1:
            let body = statement(context)
            return [head + " " + body[0]] + body.dropFirst()
        default:
            var lines = [head]
            if chance(15) { lines[0] += " " + comment() }
            let body = items(1...2) { $0.statement(context) }
            return lines + body.flatMap { Self.indented($0) }
        }
    }
}
