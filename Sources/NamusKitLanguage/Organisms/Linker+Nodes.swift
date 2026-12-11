extension Linker {
    // MARK: Nodes

    mutating func check(_ node: Node, in outer: NodeScope, at pointer: JSONPointer) {
        var scope = outer
        let file = scope.file
        ownNodes[scope.owner, default: 0] += 1
        if let id = node.id, !nodeIDs.insert(id).inserted {
            report(
                .duplicateNodeID,
                file: file,
                at: pointer.appending("id"),
                "Another node in this file has the id \(id). Each node's id is unique in its screen."
            )
        }
        if node.accessibility.isHeader { foundHeader = true }
        if let condition = node.condition {
            check(
                condition,
                fits: .bool,
                isRequired: false,
                in: scope.formulas,
                file: file,
                at: pointer.appending("if")
            )
            scope.formulas = scope.formulas.adding(FormulaTypeChecker.facts(of: condition.syntax))
            if scope.formulas.readsRemote(condition) { scope.isGated = true }
        }
        guard let schema = vocabulary.components[node.type] else {
            return report(
                .unknownComponent,
                file: file,
                at: pointer.appending("type"),
                "No kit and nothing in the app's Swift registers a component named \(node.type)."
            )
        }

        checkModifiers(node.modifiers, in: scope, at: pointer.appending("modifiers"))
        // Disabling, concealing or drawing a node as a skeleton decides whether a person can use its events.
        var eventScope = scope
        for flag in [node.modifiers.disabled, node.modifiers.concealed, node.modifiers.skeleton] {
            if case .formula(let formula)? = flag, scope.formulas.readsRemote(formula) { eventScope.isGated = true }
        }
        checkAccessibility(node, schema: schema, in: eventScope, at: pointer)

        var slotScopes: [Identifier: NodeScope] = [:]
        switch node.type {
        case .forEach:
            slotScopes["content"] = checkForEach(node, in: scope, at: pointer)
        case .dataPhase:
            slotScopes = checkDataPhase(node, in: scope, at: pointer)
        case .fragment:
            checkFragmentNode(node, in: scope, at: pointer)
        default:
            checkProperties(node, schema: schema, in: scope, at: pointer)
        }

        for name in node.events.keys.sorted() {
            guard let actions = node.events[name] else { continue }
            let eventPointer = pointer.appending("on").appending(name.rawValue)
            guard let event = schema.events.first(where: { $0.name == name }) else {
                let events = schema.events.map(\.name.rawValue).joined(separator: ", ")
                report(
                    .unknownEvent,
                    file: file,
                    at: eventPointer,
                    """
                    \(node.type) has no event \
                    \(name)\(events.isEmpty ? "; it reports none, so put a Button around it" : "; it has: \(events)").
                    """
                )
                continue
            }
            check(actions, isUserAction: event.isUserAction, depth: 1, in: eventScope, at: eventPointer)
        }

        if !node.children.isEmpty && !schema.acceptsChildren {
            report(
                .childrenNotAllowed,
                file: file,
                at: pointer.appending("children"),
                "\(node.type) holds no children. Put them in a slot, or in a stack."
            )
        }
        if node.children.count > limits.children {
            report(
                .outOfRange,
                file: file,
                at: pointer.appending("children"),
                "A node holds at most \(limits.children) children. Use ForEach for long lists."
            )
        }
        for (index, child) in node.children.enumerated() {
            check(child, in: scope, at: pointer.appending("children").appending(index))
        }
        let slotNames = Set(schema.slots.map(\.name))
        for name in node.slots.keys.sorted() where !slotNames.contains(name) {
            report(
                .unknownSlot,
                file: file,
                at: pointer.appending("slots").appending(name.rawValue),
                "\(node.type) has no slot \(name)."
            )
        }
        for slot in schema.slots where slot.isRequired && node.slots[slot.name] == nil {
            report(
                .missingSlot,
                file: file,
                at: pointer.appending("slots"),
                "\(node.type) needs its \(slot.name) slot filled."
            )
        }
        for name in node.slots.keys.sorted() where slotNames.contains(name) {
            if let slot = node.slots[name] {
                check(slot, in: slotScopes[name] ?? scope, at: pointer.appending("slots").appending(name.rawValue))
            }
        }
        if let fallback = node.fallback {
            check(fallback, in: scope, at: pointer.appending("fallback"))
        }
    }

    /// Checks a node's properties against its component's schema.
    mutating func checkProperties(
        _ node: Node,
        schema: ComponentSchema,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let file = scope.file
        for name in node.properties.keys.sorted() {
            guard let value = node.properties[name] else { continue }
            let propertyPointer = pointer.appending("props").appending(name.rawValue)
            guard let property = schema.property(named: name) else {
                let names = schema.properties.map(\.name.rawValue).joined(separator: ", ")
                report(
                    .unknownProperty,
                    file: file,
                    at: propertyPointer,
                    "\(node.type) has no property \(name). Its properties are: \(names.isEmpty ? "none" : names)."
                )
                continue
            }
            // A node with a fallback draws it when a required property has no value.
            let isRequired = property.isRequired && node.fallback == nil
            checkProperty(value, property, isRequired: isRequired, in: scope, at: propertyPointer)
            // A component's own value, such as whether it's visible or which rows it lists, can decide whether a
            // person reaches what it holds; words only show.
            if case .formula(let formula) = value, property.type.unwrapped != .text,
               scope.formulas.readsRemote(formula),
               containsFeature(node, lists: scope.screen?.actionLists ?? [:], seen: []) {
                reportRemoteGate(file: file, at: propertyPointer)
            }
        }
        let missing = schema.properties.filter { $0.isRequired && node.properties[$0.name] == nil }.map(\.name.rawValue)
        if !missing.isEmpty {
            report(
                .missingProperty,
                file: file,
                at: pointer.appending("props"),
                "\(node.type) needs: \(missing.joined(separator: ", "))."
            )
        }
    }

    mutating func checkProperty(
        _ value: PropertyValue,
        _ property: ComponentSchema.Property,
        isRequired: Bool,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let file = scope.file
        switch property.input {
        case .constant:
            guard case .literal(let literal) = value else {
                return report(
                    .constantRequired,
                    file: file,
                    at: pointer,
                    "\(property.name) is fixed when the app is checked: give a literal."
                )
            }
            checkLiteral(literal, fits: property.type, file: file, at: pointer)
        case .binding:
            guard case .binding(let path) = value else {
                return report(
                    .bindingRequired,
                    file: file,
                    at: pointer,
                    """
                    \(property.name) reads and writes state: give {\"bind\": \"screen.<key>\"} or {\"bind\": \
                    \"app.<key>\"}.
                    """
                )
            }
            guard let declaration = stateDeclaration(path, in: scope, at: pointer.appending("bind")) else { return }
            if table.checked(declaration.type) != table.checked(property.type) {
                report(
                    .typeMismatch,
                    file: file,
                    at: pointer.appending("bind"),
                    "\(property.name) binds to state of type \(property.type); \(path) is \(declaration.type)."
                )
            }
        case .value:
            if property.type.unwrapped == .text {
                return checkText(value, isRequired: isRequired, in: scope, at: pointer)
            }
            switch value {
            case .literal(let literal):
                checkLiteral(literal, fits: property.type, file: file, at: pointer)
            case .formula(let formula):
                check(formula, fits: property.type, isRequired: isRequired, in: scope.formulas, file: file, at: pointer)
            case .localized, .verbatim:
                report(
                    .typeMismatch,
                    file: file,
                    at: pointer,
                    "Words go only in a property of type text; \(property.name) is \(property.type)."
                )
            case .binding:
                report(
                    .bindingNotWritable,
                    file: file,
                    at: pointer,
                    "\(property.name) only reads its value: give a formula, not a binding."
                )
            }
        }
    }

    mutating func checkUnknownProperties(
        _ node: Node,
        allowed: Set<Identifier>,
        at pointer: JSONPointer,
        file: String
    ) {
        for name in node.properties.keys.sorted() where !allowed.contains(name) {
            report(
                .unknownProperty,
                file: file,
                at: pointer.appending(name.rawValue),
                """
                \(node.type) has no property \(name). Its properties are: \
                \(allowed.map(\.rawValue).sorted().joined(separator: ", ")).
                """
            )
        }
    }
}
