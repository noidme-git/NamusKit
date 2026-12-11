import Foundation
import NamusKitWire

extension DefinitionDecoder {
    // MARK: Parts

    mutating func node(_ value: Object) -> Node {
        let modifiers = value.optionalObject("modifiers")
        let accessibility = value.optionalObject("a11y")
        return Node(
            type: parse(value.member("type"), "component type", placeholder: .fragment, ComponentType.init(rawValue:)),
            id: value.optionalIdentifier("id"),
            condition: value.optional("if").flatMap { formula($0) },
            properties: value.optionalObject("props")?.identifierMap { propertyValue($0) }.compactMapValues { $0 }
                ?? [:],
            modifiers: modifiers.map { self.modifiers($0) } ?? Node.Modifiers(),
            accessibility: accessibility.map { self.accessibility($0) } ?? Node.Accessibility(),
            events: value.optionalObject("on")?.identifierMap { actions($0) } ?? [:],
            children: value.optional("children")?.elements.map { node($0) } ?? [],
            slots: value.optionalObject("slots")?.identifierMap { node($0) } ?? [:],
            fallback: value.optional("fallback").map { node($0) }
        )
    }

    mutating func modifiers(_ value: Object) -> Node.Modifiers {
        var modifiers = Node.Modifiers()
        if let padding = value.optional("padding") {
            if case .string(let name) = padding.json, let spacing = Node.Modifiers.Spacing(rawValue: name) {
                modifiers.padding = .all(spacing)
            } else {
                let edges = Set(padding.member("edges").strings.compactMap(Node.Modifiers.PaddingEdge.init(rawValue:)))
                let amount = parse(
                    padding.member("amount"), "spacing", placeholder: .medium, Node.Modifiers.Spacing.init(rawValue:)
                )
                modifiers.padding = .edges(edges, amount)
            }
        }
        modifiers.surface = value.optional("surface").flatMap { propertyValue($0) }
        if let frame = value.optionalObject("frame") {
            modifiers.frame = Node.Modifiers.Frame(
                width: frame.optionalString("width").flatMap(Node.Modifiers.Sizing.init(rawValue:)),
                height: frame.optionalString("height").flatMap(Node.Modifiers.Sizing.init(rawValue:)),
                alignment: frame.optionalString("alignment").flatMap(Node.Modifiers.ContentAlignment.init(rawValue:))
            )
        }
        modifiers.disabled = value.optional("disabled").flatMap { propertyValue($0) }
        modifiers.concealed = value.optional("concealed").flatMap { propertyValue($0) }
        modifiers.skeleton = value.optional("skeleton").flatMap { propertyValue($0) }
        modifiers.isPrivacySensitive = value.optionalBool("privacySensitive")
        modifiers.legibilityScrim = value.optionalString("legibilityScrim").flatMap(
            Node.Modifiers.ScrimEdge.init(rawValue:)
        )
        modifiers.componentTokens = tokens(value.optionalObject("componentTokens"))
        return modifiers
    }

    mutating func accessibility(_ value: Object) -> Node.Accessibility {
        var accessibility = Node.Accessibility()
        accessibility.label = value.optional("label").flatMap { propertyValue($0) }
        accessibility.hint = value.optional("hint").flatMap { propertyValue($0) }
        accessibility.value = value.optional("value").flatMap { propertyValue($0) }
        accessibility.isHidden = value.bool("hidden")
        accessibility.isHeader = value.bool("isHeader")
        accessibility.combinesChildren = value.bool("combine")
        accessibility.sortPriority = value.optionalInteger("sortPriority")
        accessibility.actions = value.optional("actions")?.elements.map { action in
            Node.Accessibility.CustomAction(
                name: propertyValue(action.member("name")) ?? .verbatim(""),
                actions: actions(action.member("do"))
            )
        } ?? []
        return accessibility
    }

    mutating func actions(_ value: Object) -> [Action] {
        value.elements.compactMap { action($0) }
    }

    mutating func action(_ value: Object) -> Action? {
        let name = value.string("do")
        let with = arguments(value.optionalObject("with"))
        let effect: Action.Effect
        switch name {
        case "state.set":
            guard let path = StatePath(value.string("path")), let argument = argument(value.member("value")) else {
                return nil
            }
            effect = .setState(path, argument)
        case "state.reset":
            guard let path = StatePath(value.string("path")) else { return nil }
            effect = .resetState(path)
        case "navigate.push": effect = .push(screen: value.identifier("screen"), arguments: with)
        case "navigate.present":
            effect = .present(
                screen: value.identifier("screen"),
                arguments: with,
                style: parse(
                    value.optional("style"),
                    "presentation style",
                    absent: .sheet,
                    Action.PresentationStyle.init(rawValue:)
                )
            )
        case "navigate.back": effect = .back
        case "navigate.dismiss": effect = .dismiss
        case "navigate.tab": effect = .selectTab(value.identifier("tab"))
        case "alert.show": effect = .showAlert(value.identifier("alert"))
        case "data.reload": effect = .reload(source: value.identifier("source"))
        case "data.loadMore": effect = .loadMore(source: value.identifier("source"))
        case "theme.choose": effect = .chooseTheme(value.identifier("theme"))
        case "run": effect = .run(value.identifier("actions"))
        case "api.send": effect = .send(endpoint: value.qualifiedName("endpoint"), arguments: with)
        case "link.open": effect = .openLink(value.identifier("link"), arguments: with)
        case "share.show":
            if let text = value.optional("text") {
                guard let content = propertyValue(text) else { return nil }
                effect = .share(.text(content))
            } else {
                effect = .share(.link(value.identifier("link"), arguments: with))
            }
        case "permission.request":
            effect = .requestPermission(
                parse(
                    value.member("permission"),
                    "permission",
                    placeholder: .notifications,
                    SystemPermission.init(rawValue:)
                )
            )
        default:
            guard let capability = QualifiedName(rawValue: name) else { return nil }
            effect = .capability(capability, arguments: with)
        }
        return Action(
            effect: effect,
            condition: value.optional("if").flatMap { formula($0) },
            onSuccess: value.optional("then").map { actions($0) } ?? [],
            onFailure: value.optional("catch").map { actions($0) } ?? [],
            onCompletion: value.optional("finally").map { actions($0) } ?? []
        )
    }

    mutating func stateDeclarations(_ value: Object?) -> [Identifier: StateDeclaration] {
        value?.identifierMap { declaration in
            StateDeclaration(
                type: valueType(declaration.member("type")) ?? .string,
                initial: literal(declaration.member("initial")),
                range: range(declaration.optional("range")),
                maximumLength: declaration.optionalInteger("maxLength"),
                isPersisted: declaration.bool("persist"),
                isSensitive: declaration.bool("sensitive")
            )
        } ?? [:]
    }

    mutating func parameters(_ value: Object?) -> [Identifier: ValueType] {
        value?.identifierMap { valueType($0) }.compactMapValues { $0 } ?? [:]
    }

    mutating func arguments(_ value: Object?) -> [Identifier: ArgumentValue] {
        value?.identifierMap { argument($0) }.compactMapValues { $0 } ?? [:]
    }

    func tokens(_ value: Object?) -> [Identifier: [Identifier: Literal]] {
        var tokens: [Identifier: [Identifier: Literal]] = [:]
        for (component, values) in value?.sortedMembers ?? [] {
            guard let component = Identifier(rawValue: component) else { continue }
            var entries: [Identifier: Literal] = [:]
            for (token, literal) in values.sortedMembers {
                if let token = Identifier(rawValue: token) { entries[token] = self.literal(literal) }
            }
            tokens[component] = entries
        }
        return tokens
    }

    mutating func range(_ value: Object?) -> ClosedRange<Double>? {
        guard let value else { return nil }
        let bounds = value.elements.map(\.numberValue)
        guard bounds.count == 2, bounds[0] <= bounds[1] else {
            reject(Diagnostic(
                .outOfRange, file: file, at: value.pointer,
                "A range is [lowest, highest], with the lowest first."
            ))
            return nil
        }
        return bounds[0]...bounds[1]
    }

    func part(_ value: Object) -> DataDefinition.Part {
        if case .string(let text) = value.json { return .fixed(text) }
        return .parameter(value.identifier("param"))
    }

    // MARK: Values

    func literal(_ value: Object) -> Literal {
        Self.literal(value.json)
    }

    static func literal(_ value: JSONValue) -> Literal {
        switch value {
        case .null, .object: .null
        case .bool(let flag): .bool(flag)
        case .number(let number): .number(number)
        case .string(let text): .string(text)
        case .array(let elements): .list(elements.map(literal))
        }
    }

    mutating func formula(_ value: Object) -> Formula? {
        let source = value.string("=")
        var parser = FormulaParser(limits: limits)
        do {
            return Formula(source: source, syntax: try parser.parse(source))
        } catch {
            reject(error.diagnostic(file: file, at: value.pointer.appending("=")))
            return nil
        }
    }

    mutating func argument(_ value: Object) -> ArgumentValue? {
        if case .object = value.json { return formula(value).map(ArgumentValue.formula) }
        return .literal(literal(value))
    }

    mutating func localizedText(_ value: Object) -> LocalizedText {
        LocalizedText(
            key: StringKey(rawValue: value.string("string")) ?? "invalid",
            arguments: value.optional("args")?.elements.compactMap { argument($0) } ?? []
        )
    }

    mutating func propertyValue(_ value: Object) -> PropertyValue? {
        guard case .object(let members) = value.json else { return .literal(literal(value)) }
        if members["="] != nil { return formula(value).map(PropertyValue.formula) }
        if members["string"] != nil { return .localized(localizedText(value)) }
        if let text = members["verbatim"], case .string(let words) = text { return .verbatim(words) }
        if case .string(let path)? = members["bind"], let statePath = StatePath(path) { return .binding(statePath) }
        return nil
    }

    mutating func valueType(_ value: Object) -> ValueType? {
        guard let type = ValueType(parsing: value.stringValue) else {
            reject(Diagnostic(
                .invalidType, file: file, at: value.pointer,
                "Expected a type: a built-in name or an upper camel case name, such as list<Product>?."
            ))
            return nil
        }
        return type
    }
}
