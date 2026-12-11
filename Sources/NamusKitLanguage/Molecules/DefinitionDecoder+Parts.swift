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
            properties: value.optionalObject("props")?.identifierMap { propertyValue($0) }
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
        modifiers.surface = value.optional("surface").map { propertyValue($0) }
        if let frame = value.optionalObject("frame") {
            modifiers.frame = Node.Modifiers.Frame(
                width: frame.optionalString("width").flatMap(Node.Modifiers.Sizing.init(rawValue:)),
                height: frame.optionalString("height").flatMap(Node.Modifiers.Sizing.init(rawValue:)),
                alignment: frame.optionalString("alignment").flatMap(Node.Modifiers.ContentAlignment.init(rawValue:))
            )
        }
        modifiers.disabled = value.optional("disabled").map { propertyValue($0) }
        modifiers.concealed = value.optional("concealed").map { propertyValue($0) }
        modifiers.skeleton = value.optional("skeleton").map { propertyValue($0) }
        modifiers.isPrivacySensitive = value.optionalBool("privacySensitive")
        modifiers.legibilityScrim = value.optionalString("legibilityScrim").flatMap(
            Node.Modifiers.ScrimEdge.init(rawValue:)
        )
        modifiers.componentTokens = tokens(value.optionalObject("componentTokens"))
        return modifiers
    }

    mutating func accessibility(_ value: Object) -> Node.Accessibility {
        var accessibility = Node.Accessibility()
        accessibility.label = value.optional("label").map { propertyValue($0) }
        accessibility.hint = value.optional("hint").map { propertyValue($0) }
        accessibility.value = value.optional("value").map { propertyValue($0) }
        accessibility.isHidden = value.bool("hidden")
        accessibility.isHeader = value.bool("isHeader")
        accessibility.combinesChildren = value.bool("combine")
        accessibility.sortPriority = value.optionalInteger("sortPriority")
        accessibility.actions = value.optional("actions")?.elements.map { action in
            Node.Accessibility.CustomAction(
                name: propertyValue(action.member("name")),
                actions: actions(action.member("do"))
            )
        } ?? []
        return accessibility
    }

    mutating func actions(_ value: Object) -> [Action] {
        value.elements.compactMap { action($0) }
    }

    /// An action: its effect, its `if`, and what runs after it; nil when its effect can't be built.
    mutating func action(_ value: Object) -> Action? {
        guard let effect = effect(value) else { return nil }
        return Action(
            effect: effect,
            condition: value.optional("if").flatMap { formula($0) },
            onSuccess: value.optional("then").map { actions($0) } ?? [],
            onFailure: value.optional("catch").map { actions($0) } ?? [],
            onCompletion: value.optional("finally").map { actions($0) } ?? []
        )
    }

    /// The effect `do` names, by family; anything else is a capability's qualified name.
    private mutating func effect(_ value: Object) -> Action.Effect? {
        let name = value.string("do")
        switch name {
        case "state.set", "state.reset":
            return stateEffect(name, value)
        case "navigate.push", "navigate.present", "navigate.back", "navigate.dismiss", "navigate.tab":
            return navigationEffect(name, value)
        case "alert.show", "data.reload", "data.loadMore", "theme.choose", "run":
            return screenEffect(name, value)
        case "api.send", "link.open", "share.show":
            return outgoingEffect(name, value)
        case "permission.request":
            let permission = value.member("permission")
            return .requestPermission(
                parse(permission, "permission", placeholder: .notifications, SystemPermission.init(rawValue:))
            )
        default:
            guard let capability = QualifiedName(rawValue: name) else { return nil }
            return .capability(capability, arguments: arguments(value.optionalObject("with")))
        }
    }

    /// `state.set` or `state.reset`.
    private mutating func stateEffect(_ name: String, _ value: Object) -> Action.Effect? {
        guard let path = StatePath(value.string("path")) else { return nil }
        guard name == "state.set" else { return .resetState(path) }
        return argument(value.member("value")).map { .setState(path, $0) }
    }

    /// `navigate.push`, `navigate.present`, `navigate.back`, `navigate.dismiss` or `navigate.tab`.
    private mutating func navigationEffect(_ name: String, _ value: Object) -> Action.Effect {
        switch name {
        case "navigate.push":
            return .push(screen: value.identifier("screen"), arguments: arguments(value.optionalObject("with")))
        case "navigate.present":
            let style = parse(
                value.optional("style"),
                "presentation style",
                absent: .sheet,
                Action.PresentationStyle.init(rawValue:)
            )
            return .present(
                screen: value.identifier("screen"),
                arguments: arguments(value.optionalObject("with")),
                style: style
            )
        case "navigate.back": return .back
        case "navigate.dismiss": return .dismiss
        default: return .selectTab(value.identifier("tab"))
        }
    }

    /// `alert.show`, `data.reload`, `data.loadMore`, `theme.choose` or `run`: effects on the screen itself.
    private func screenEffect(_ name: String, _ value: Object) -> Action.Effect {
        switch name {
        case "alert.show": .showAlert(value.identifier("alert"))
        case "data.reload": .reload(source: value.identifier("source"))
        case "data.loadMore": .loadMore(source: value.identifier("source"))
        case "theme.choose": .chooseTheme(value.identifier("theme"))
        default: .run(value.identifier("actions"))
        }
    }

    /// `api.send`, `link.open` or `share.show`: effects that send something out of the app.
    private mutating func outgoingEffect(_ name: String, _ value: Object) -> Action.Effect {
        let with = arguments(value.optionalObject("with"))
        switch name {
        case "api.send":
            return .send(endpoint: value.qualifiedName("endpoint"), arguments: with)
        case "link.open":
            return .openLink(value.identifier("link"), arguments: with)
        default:
            if let text = value.optional("text") { return .share(.text(propertyValue(text))) }
            return .share(.link(value.identifier("link"), arguments: with))
        }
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
            reject(error.diagnostic(in: source, file: file, at: value.pointer.appending("=")))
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

    /// The value of a property, a label or a title: a literal, a formula, words, untranslated words or a binding.
    ///
    /// A formula that doesn't parse is refused where it's read. An object that is none of these, which the shape
    /// check doesn't let through, means the grammar and this decoder disagree, and the file is refused here. In both
    /// cases `.literal(.null)` only stands in until ``decode(_:kind:)`` returns nil for the refused file.
    mutating func propertyValue(_ value: Object) -> PropertyValue {
        let placeholder = PropertyValue.literal(.null)
        guard case .object(let members) = value.json else { return .literal(literal(value)) }
        if members["="] != nil { return formula(value).map(PropertyValue.formula) ?? placeholder }
        if members["string"] != nil { return .localized(localizedText(value)) }
        if case .string(let words)? = members["verbatim"] { return .verbatim(words) }
        if case .string(let path)? = members["bind"], let statePath = StatePath(path) { return .binding(statePath) }
        reject(Diagnostic(
            .invalidFormat, file: file, at: value.pointer,
            """
            The grammar allows this value, and the reader can't build one from it: it's none of a formula, words, \
            untranslated words or a binding. The file is refused.
            """
        ))
        return placeholder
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
