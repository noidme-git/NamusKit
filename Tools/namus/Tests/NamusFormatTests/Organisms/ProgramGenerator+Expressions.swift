/// Expressions at every level of precedence, arguments, parameters and types (5.5, 5.9).
extension ProgramGenerator {
    /// An expression whose loosest operator binds at least as tightly as `level`: 1 is `? :`, 2 `??`, 3 `||`, 4 `&&`,
    /// 5 equality, 6 comparison, 7 `+` and `-`, 8 `*`, `/` and `%` (5.9). Comparisons never chain (N1033), and a
    /// prefix operator never doubles (N1034).
    mutating func expression(_ level: Int = 1) -> String {
        guard expressionDepth > 0, chance(40) else { return unary() }
        return nested { generator in
            let chosen = generator.number(level...8)
            switch chosen {
            case 1:
                let condition = generator.expression(2)
                let then = generator.expression(1)
                return "\(condition) ? \(then) : \(generator.expression(1))"
            case 2:
                let value = generator.expression(3)
                return "\(value) ?? \(generator.expression(2))"
            case 3, 4:
                let left = generator.expression(chosen)
                return "\(left) \(chosen == 3 ? "||" : "&&") \(generator.expression(chosen + 1))"
            case 5, 6:
                let left = generator.expression(chosen + 1)
                let operators = chosen == 5 ? ["==", "!="] : ["<", "<=", ">", ">="]
                let mark = generator.pick(operators)
                return "\(left) \(mark) \(generator.expression(chosen + 1))"
            case 7:
                let left = generator.expression(7)
                let mark = generator.pick(["+", "-"])
                return "\(left) \(mark) \(generator.expression(8))"
            default:
                let left = generator.expression(8)
                let mark = generator.pick(["*", "/", "%"])
                return "\(left) \(mark) \(generator.unary())"
            }
        }
    }

    /// A postfix expression with a prefix operator now and then.
    mutating func unary() -> String {
        let prefix = chance(10) ? pick(["!", "-"]) : ""
        return prefix + postfix()
    }

    /// A primary, and then member accesses, record updates, indexes and calls now and then.
    mutating func postfix() -> String {
        var (text, goesOn) = primary()
        guard goesOn, expressionDepth > 0 else { return text }
        for _ in 0..<number(0...2) {
            switch number(0...5) {
            case 0, 1: text += "." + identifier()
            case 2: text += "." + typeName()
            case 3:
                let fields = nested { generator in
                    generator.some(1...2) { generator in
                        let name = generator.identifier()
                        return "\(name): \(generator.expression())"
                    }
                }
                text += ".with" + bracketList("(", fields, ")")
            case 4: text += "[" + nested { $0.expression() } + "]"
            default: text += arguments()
            }
        }
        return text
    }

    /// A primary (5.9), and whether a postfix operation may follow it here: never after a number, which a `.` would
    /// run into, nor after a keyword literal, a block string or an implicit member.
    mutating func primary() -> (text: String, goesOn: Bool) {
        switch number(0...13) {
        case 0: return (integer(), false)
        case 1: return (decimal(), false)
        case 2: return (duration(), false)
        case 3, 4: return (stringLiteral(), true)
        case 5: return (chance(25) ? blockStringLiteral() : pick(["true", "false", "null"]), false)
        case 9...13 where expressionDepth > 0: return compoundPrimary()
        default: return (identifier(), true)
        }
    }

    /// A primary that holds other expressions: a type's call, an implicit member, parentheses or a collection.
    private mutating func compoundPrimary() -> (text: String, goesOn: Bool) {
        switch number(0...4) {
        case 0:
            let name = typeName()
            return (name + (chance(60) ? arguments() : ""), true)
        case 1:
            let name = pick(Self.caseNames)
            return ("." + name + (chance(40) ? arguments() : ""), false)
        case 2: return ("(" + nested { $0.expression() } + ")", true)
        default: return (collection(), true)
        }
    }

    /// A list or map literal, empty or not (A10).
    mutating func collection() -> String {
        switch number(0...3) {
        case 0: return chance(50) ? "[]" : "[:]"
        case 1:
            let entries = nested { generator in
                generator.some(1...3) { generator in
                    let key = generator.expression()
                    return "\(key): \(generator.expression())"
                }
            }
            return bracketList("[", entries, "]")
        default:
            let elements = nested { $0.some(1...3) { $0.expression() } }
            return bracketList("[", elements, "]")
        }
    }

    /// An argument list: labelled and unlabelled values, bindings and lambdas.
    mutating func arguments() -> String {
        guard expressionDepth > 0 else { return "()" }
        let elements = nested { generator in
            generator.some(0...3) { generator in
                let label = generator.chance(50) ? generator.identifier() + ": " : ""
                return label + generator.argumentValue()
            }
        }
        return bracketList("(", elements, ")")
    }

    /// What an argument passes: an expression, a binding now and then, or a lambda (5.9, A8, A9).
    mutating func argumentValue() -> String {
        switch number(0...11) {
        case 0: return "$" + namePath()
        case 1:
            if chance(60) {
                let name = identifier()
                return "\(name) => \(expression())"
            }
            let first = identifier()
            let second = identifier()
            return "(\(first), \(second)) => \(expression())"
        default: return expression()
        }
    }

    // MARK: - Parameters and types

    /// A parameter list, with slots in a component's (5.5).
    mutating func parameters(slots: Bool) -> String {
        let elements = some(0...3) { generator in
            if slots, generator.chance(25) {
                let name = generator.pick(Self.slotNames)
                let inner = generator.chance(30) ? generator.parameters(slots: false) : ""
                return "slot \(name)\(inner)\(generator.chance(30) ? "?" : "")"
            }
            let name = generator.identifier()
            let type = generator.typeSpec()
            return "\(name): \(type)" + (generator.chance(15) ? " = \(generator.expression())" : "")
        }
        return bracketList("(", elements, ")")
    }

    /// Type parameters now and then.
    mutating func typeParameters() -> String {
        guard chance(20) else { return "" }
        let elements = some(1...2) { generator in
            let name = generator.pick(["T", "Key", "Value", "Item"])
            let bound = generator.chance(40)
                ? ": " + generator.pick(["equatable", "keyable", "numeric", "ordered"]) : ""
            return name + bound
        }
        return "<" + elements.joined(separator: ", ") + ">"
    }

    /// A type with now and then a refinement and a mark (5.5).
    mutating func typeSpec() -> String {
        var text: String
        switch number(0...9) {
        case 0:
            let inputs = some(0...2) { $0.type() }
            text = "(" + inputs.joined(separator: ", ") + ") -> " + type()
        case 1: text = "binding " + type()
        default: text = type()
        }
        if chance(12) {
            if chance(50) {
                let low = signedNumber()
                text += " in \(low)...\(signedNumber())"
            } else {
                text += " max \(integer())"
            }
        }
        if chance(60) { text += pick([" plain", " sensitive"]) }
        return text
    }

    /// A number with a `-` now and then.
    mutating func signedNumber() -> String {
        let sign = chance(30) ? "-" : ""
        return sign + (chance(50) ? integer() : decimal())
    }

    /// A type: built in or named, qualified now and then, with type arguments and `?` now and then.
    mutating func type(nesting: Int = 2) -> String {
        var text: String
        if nesting > 0, chance(20) {
            let generic = pick(["list", "map", "loadable", "result"])
            let arguments = some(generic == "map" || generic == "result" ? 2...2 : 1...1) {
                $0.type(nesting: nesting - 1)
            }
            text = generic + "<" + arguments.joined(separator: ", ") + ">"
        } else {
            let qualifier = chance(10) ? identifier() + "." : ""
            let builtIn = ["integer", "decimal", "string", "bool", "money", "date", "duration", "id", "image", "text"]
            text = qualifier + (chance(50) ? pick(builtIn) : typeName())
        }
        return text + (chance(15) ? "?" : "")
    }
}
