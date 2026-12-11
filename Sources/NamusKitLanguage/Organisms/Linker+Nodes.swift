extension Linker {
    // MARK: Nodes

    /// Checks a node and everything it holds: its guards, its component's properties, its events, its children, its
    /// slots and its fallback.
    mutating func check(_ node: Node, in outer: NodeScope, at pointer: JSONPointer) {
        ownNodes[outer.owner, default: 0] += 1
        checkIdentity(of: node, file: outer.file, at: pointer)
        let scope = checkGuards(of: node, in: outer, at: pointer)
        guard let schema = vocabulary.components[node.type] else {
            return report(
                .unknownComponent,
                file: scope.file,
                at: pointer.appending("type"),
                "No kit and nothing in the app's Swift registers a component named \(node.type)."
            )
        }
        checkModifiers(node.modifiers, in: scope, at: pointer.appending("modifiers"))
        checkAccessibility(node, schema: schema, in: scope, at: pointer)
        let slotScopes = checkContent(of: node, schema: schema, in: scope, at: pointer)
        checkEvents(of: node, schema: schema, in: scope, at: pointer)
        checkChildren(of: node, schema: schema, in: scope, at: pointer)
        checkSlots(of: node, schema: schema, scopes: slotScopes, in: scope, at: pointer)
        if let fallback = node.fallback {
            check(fallback, in: scope, at: pointer.appending("fallback"))
        }
    }

    /// The node's id, unique in its file, and whether it marks a heading.
    private mutating func checkIdentity(of node: Node, file: String, at pointer: JSONPointer) {
        if let id = node.id, !nodeIDs.insert(id).inserted {
            report(
                .duplicateNodeID,
                file: file,
                at: pointer.appending("id"),
                "Another node in this file has the id \(id). Each node's id is unique in its screen."
            )
        }
        if node.accessibility.isHeader { foundHeader = true }
    }

    /// The node's `if`, whose facts hold in the node, and the scope the node and everything it holds are checked in.
    /// The scope is gated when the `if`, or a `disabled`, `concealed` or `skeleton`, reads a remote value: each of
    /// them decides whether a person can use the node and every node it holds.
    private mutating func checkGuards(of node: Node, in outer: NodeScope, at pointer: JSONPointer) -> NodeScope {
        var scope = outer
        if let condition = node.condition {
            check(
                condition,
                fits: .bool,
                isRequired: false,
                in: scope.formulas,
                file: scope.file,
                at: pointer.appending("if")
            )
            scope.formulas = scope.formulas.adding(FormulaTypeChecker.facts(of: condition.syntax))
            if scope.formulas.readsRemote(condition) { scope.isGated = true }
        }
        for flag in [node.modifiers.disabled, node.modifiers.concealed, node.modifiers.skeleton] {
            if case .formula(let formula)? = flag, scope.formulas.readsRemote(formula) { scope.isGated = true }
        }
        return scope
    }

    /// The node's properties, by the kind of node; returns the scopes its slots are checked in, when they differ.
    private mutating func checkContent(
        of node: Node,
        schema: ComponentSchema,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) -> [Identifier: NodeScope] {
        switch node.type {
        case .forEach:
            return ["content": checkForEach(node, in: scope, at: pointer)]
        case .dataPhase:
            return checkDataPhase(node, in: scope, at: pointer)
        case .fragment:
            checkFragmentNode(node, in: scope, at: pointer)
        default:
            checkProperties(node, schema: schema, in: scope, at: pointer)
        }
        return [:]
    }

    /// The node's events: each one its component reports, with its actions.
    private mutating func checkEvents(
        of node: Node,
        schema: ComponentSchema,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        for name in node.events.keys.sorted() {
            guard let actions = node.events[name] else { continue }
            let eventPointer = pointer.appending("on").appending(name.rawValue)
            guard let event = schema.events.first(where: { $0.name == name }) else {
                let events = schema.events.map(\.name.rawValue).joined(separator: ", ")
                report(
                    .unknownEvent,
                    file: scope.file,
                    at: eventPointer,
                    """
                    \(node.type) has no event \
                    \(name)\(events.isEmpty ? "; it reports none, so put a Button around it" : "; it has: \(events)").
                    """
                )
                continue
            }
            check(actions, isUserAction: event.isUserAction, depth: 1, in: scope, at: eventPointer)
        }
    }

    /// The node's children: allowed by its component, at most the limit, and each checked.
    private mutating func checkChildren(
        of node: Node,
        schema: ComponentSchema,
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let childrenPointer = pointer.appending("children")
        if !node.children.isEmpty && !schema.acceptsChildren {
            report(
                .childrenNotAllowed,
                file: scope.file,
                at: childrenPointer,
                "\(node.type) holds no children. Put them in a slot, or in a stack."
            )
        }
        if node.children.count > limits.children {
            report(
                .outOfRange,
                file: scope.file,
                at: childrenPointer,
                "A node holds at most \(limits.children) children. Use ForEach for long lists."
            )
        }
        for (index, child) in node.children.enumerated() {
            check(child, in: scope, at: childrenPointer.appending(index))
        }
    }

    /// The node's slots: each one its component has, every required one filled, and each checked in its own scope.
    private mutating func checkSlots(
        of node: Node,
        schema: ComponentSchema,
        scopes: [Identifier: NodeScope],
        in scope: NodeScope,
        at pointer: JSONPointer
    ) {
        let slotsPointer = pointer.appending("slots")
        let slotNames = Set(schema.slots.map(\.name))
        for name in node.slots.keys.sorted() where !slotNames.contains(name) {
            report(
                .unknownSlot,
                file: scope.file,
                at: slotsPointer.appending(name.rawValue),
                "\(node.type) has no slot \(name)."
            )
        }
        for slot in schema.slots where slot.isRequired && node.slots[slot.name] == nil {
            report(.missingSlot, file: scope.file, at: slotsPointer, "\(node.type) needs its \(slot.name) slot filled.")
        }
        for name in node.slots.keys.sorted() where slotNames.contains(name) {
            if let slot = node.slots[name] {
                check(slot, in: scopes[name] ?? scope, at: slotsPointer.appending(name.rawValue))
            }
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
            // person reaches what it holds; words only show, and a limit only bounds the node's own binding.
            if case .formula(let formula) = value, property.type.unwrapped != .text,
               scope.formulas.readsRemote(formula),
               containsGuardedEffect(node, in: scope.screen, countsOwnBindings: false) {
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
            // A binding writes state, which a later guard could read, so a remote value can't decide it's there.
            if scope.isGated { reportRemoteGate(file: file, at: pointer.appending("bind")) }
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
