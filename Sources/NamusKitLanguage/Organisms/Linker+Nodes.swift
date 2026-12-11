extension Linker {
    // MARK: Nodes

    /// Checks a node and everything it holds: its guards, its component's properties, its events, its children, its
    /// slots and its fallback.
    mutating func check(_ node: Node, in outer: NodeScope, at pointer: JSONPointer) {
        ownNodes[outer.owner, default: 0] += 1
        checkIdentity(of: node, file: outer.file, at: pointer)
        let schema = vocabulary.components[node.type]
        let scope = checkGuards(of: node, schema: schema, in: outer, at: pointer)
        guard let schema else {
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

    /// The node's `if`, whose facts hold in the node, and the scope the node and everything it holds are checked in,
    /// gated as `remoteGate(of:schema:in:)` decides.
    private mutating func checkGuards(
        of node: Node,
        schema: ComponentSchema?,
        in outer: NodeScope,
        at pointer: JSONPointer
    ) -> NodeScope {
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
        }
        return remoteGate(of: node, schema: schema, in: scope)
    }

    /// The one place that decides whether a remote value gates a node, so every kind of node is held to the same
    /// rule. A gated node holds no guarded effect: not in its events, its accessibility actions, its children, its
    /// slots, its fallback or a fragment it inserts, and it binds no state. The node is gated when a remote value
    /// reaches:
    ///
    /// - its `if`, `disabled`, `concealed` or `skeleton`, which decide whether a person can use the node and all it
    ///   holds;
    /// - any of its properties, of any type, when it has a fallback;
    /// - a required property, of any type and with or without a fallback, through a formula that can be unavailable
    ///   at run time (see `canBeUnavailable(_:in:)`): an unavailable required value replaces the node with its
    ///   fallback or, with none, with the renderer's neutral placeholder, so the remote value picks whether the node
    ///   is there;
    /// - one of its component's own non-text values, such as whether it's visible, which rows it lists or a limit.
    ///   Words that are always there only show. A limit only bounds the node's own binding, so that binding stays,
    ///   and its state is then followed as bounded by a remote value (`RemoteReach.bounded`), which a later guard
    ///   can't read.
    ///
    /// A Fragment's other properties are arguments, followed into its parameters instead.
    private func remoteGate(of node: Node, schema: ComponentSchema?, in outer: NodeScope) -> NodeScope {
        var scope = outer
        scope.bindsUnderRemoteLimit = false
        guard !scope.isGated else { return scope }
        let context = scope.formulas
        let guards = [node.modifiers.disabled, node.modifiers.concealed, node.modifiers.skeleton]
            .flatMap { $0?.formulas ?? [] } + (node.condition.map { [$0] } ?? [])
        // Each property a remote value reaches: its declaration, and the formulas in it that read the remote value.
        let remote = node.properties.compactMap { name, value -> (ComponentSchema.Property?, [Formula])? in
            let formulas = value.formulas.filter(context.readsRemote)
            return formulas.isEmpty ? nil : (schema?.property(named: name), formulas)
        }
        let decidesPresence = remote.contains { property, formulas in
            node.fallback != nil
                || (property?.isRequired == true && formulas.contains { canBeUnavailable($0, in: context) })
        }
        if guards.contains(where: context.readsRemote) || decidesPresence {
            scope.isGated = true
        } else if remote.contains(where: { property, _ in property.map { $0.type.unwrapped != .text } ?? false }) {
            scope.isGated = true
            scope.bindsUnderRemoteLimit = true
        }
        return scope
    }

    /// Whether `formula` can be unavailable at run time where it's written: anything but reading a value that's
    /// always there. An index, arithmetic, a function or a conditional can fail (an index out of range, a division
    /// by zero, two currencies), and so can a value that may be missing.
    private func canBeUnavailable(_ formula: Formula, in context: FormulaContext) -> Bool {
        guard formula.syntax.path != nil,
              let value = try? FormulaTypeChecker(table: table).check(formula, in: context)
        else { return true }
        return value.type.isOptional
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
            // A binding writes state, which a later guard could read, so a remote value can't decide it's there; a
            // remote limit on the node only bounds it, and the state is followed from then on.
            if scope.bindsUnderRemoteLimit {
                discoveredBoundedState.insert(StateKey(path, in: scope))
            } else if scope.isGated {
                reportRemoteGate(file: file, at: pointer.appending("bind"))
            }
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
