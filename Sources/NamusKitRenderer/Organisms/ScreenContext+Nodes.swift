import Foundation
import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// What the renderer draws for a node now.
package enum NodeResolution {
    /// Nothing: the node's `if` is false or has no value.
    case hidden
    /// The node's component, with its properties resolved.
    case component(ResolvedNode, ResolvedModifiers)
    /// The node's fallback, or the neutral placeholder when it has none, for the reason given.
    case fallback(FallbackReason, Node?)
}

/// Whether a node makes an accessibility element of its own, and how its parts join it.
enum AccessibilityElement: Hashable {
    /// None: the node's label, hint, value, traits and actions go on what its component draws, so a control or a
    /// text keeps being the element VoiceOver focuses.
    case own
    /// One element of the node's parts, read together, as `a11y.combine` asks.
    case combined
    /// A group VoiceOver reads the parts inside: a layout node, such as a stack or a list, that carries a label.
    case contained
}

/// A node's modifiers and accessibility, resolved: every formula computed, every word looked up.
package struct ResolvedModifiers: Hashable {
    package var padding: Node.Modifiers.Padding?
    package var surface: SurfaceRole?
    package var frame: Node.Modifiers.Frame?
    package var isDisabled = false
    package var isConcealed = false
    package var isSkeleton = false
    package var isPrivacySensitive = false
    package var scrim: Node.Modifiers.ScrimEdge?
    package var label: String?
    package var hint: String?
    package var value: String?
    package var isHidden = false
    package var isHeader = false
    package var combinesChildren = false
    /// The element the node's accessibility is applied to.
    var element = AccessibilityElement.own
    package var sortPriority: Int?
    /// The named actions VoiceOver offers, by their words, with the index of the action in the node's list.
    package var actionNames: [String] = []
}

/// The fragment a `Fragment` node inserts, or why it can't.
package enum FragmentResolution {
    /// The fragment, and the scope its tree is drawn in.
    case fragment(FragmentDefinition, LocalScope)
    /// The reason the node's fallback is drawn instead.
    case unavailable(FallbackReason)
}

/// One row of a `ForEach`: what tells it apart, and the names it brings into scope.
package struct ForEachRow: Identifiable {
    package let id: String
    package let locals: LocalScope
}

/// What a `ForEach` draws: its rows, or its fallback when it had items and dropped every one, so the person sees that
/// something is missing. Either way it counts the items it dropped, for the report.
package enum ForEachContent {
    /// The rows to draw, and how many items were dropped.
    case rows([ForEachRow], dropped: Int)
    /// The node's fallback, because every one of its items, `dropped` of them, was dropped.
    case fallback(dropped: Int)

    /// What a list that kept `rows` and dropped `dropped` items draws: its fallback when it kept none and dropped
    /// some; its rows, none for an empty list, otherwise.
    init(keeping rows: [ForEachRow], dropping dropped: Int) {
        self = rows.isEmpty && dropped > 0 ? .fallback(dropped: dropped) : .rows(rows, dropped: dropped)
    }

    /// The rows drawn; none when the fallback is.
    var rows: [ForEachRow] {
        if case .rows(let rows, _) = self { rows } else { [] }
    }

    /// How many items were dropped.
    package var dropped: Int {
        switch self {
        case .rows(_, let dropped), .fallback(let dropped): dropped
        }
    }
}

extension ScreenContext {
    /// The schema of `type`: a standard component's, an added adapter's, or the language's own nodes'; nil when
    /// nothing in this renderer draws it.
    func schema(of type: ComponentType) -> ComponentSchema? {
        if let standard = StandardComponent(type) { return standard.schema }
        if let adapter = runtime.configuration.adapters.adapter(for: type) { return adapter.schema }
        if [ComponentType.forEach, .dataPhase, .fragment].contains(type) {
            return runtime.app.vocabulary.components[type]
        }
        return nil
    }

    /// What to draw for `node`, at `path` in its screen, with `locals` in scope.
    package func resolve(_ node: Node, at path: JSONPointer, locals: LocalScope) -> NodeResolution {
        if let condition = node.condition, !isTrue(condition, locals: locals) { return .hidden }
        guard let schema = schema(of: node.type) else { return .fallback(.noAdapter, node.fallback) }
        var entries: [Identifier: ResolvedProperties.Entry] = [:]
        var isSensitive = false
        for property in schema.properties {
            if node.type == .forEach, property.name.rawValue != "items" { continue }
            guard let given = node.properties[property.name] else {
                if property.isRequired { return .fallback(.propertyUnavailable(property.name), node.fallback) }
                continue
            }
            isSensitive = isSensitive || self.isSensitive(given, locals: locals)
            let resolved = node.type == .forEach
                ? rawEntry(given, locals: locals)
                : entry(given, as: property.type, locals: locals)
            guard let resolved else {
                if property.isRequired { return .fallback(.propertyUnavailable(property.name), node.fallback) }
                continue
            }
            entries[property.name] = resolved
        }
        if node.type == .fragment {
            for (name, given) in node.properties where name.rawValue != "fragment" {
                isSensitive = isSensitive || self.isSensitive(given, locals: locals)
            }
        }
        var modifiers = resolveModifiers(of: node, locals: locals)
        modifiers.isPrivacySensitive = modifiers.isPrivacySensitive || isSensitive
        let context = self
        let properties = ResolvedProperties(
            entries: entries,
            read: { context.boundState(at: $0) },
            write: { context.edit(node, writing: $1, at: $0, locals: locals) }
        )
        let resolved = ResolvedNode(
            type: node.type,
            properties: properties,
            path: path,
            node: node,
            locals: locals,
            actions: actions(for: node, schema: schema, at: path, locals: locals)
        )
        return .component(resolved, modifiers)
    }

    /// A person's edit of `node` through its binding: `value` written at `path`, held to its declaration, then the
    /// node's `change` list run, but only when the write changed the state. A refused write changed nothing, and
    /// neither did one of the value the state already held, as when a picker's chosen option is picked again.
    private func edit(_ node: Node, writing value: Value, at path: StatePath, locals: LocalScope) {
        guard case .success(.changed) = write(value, at: path), let change = node.events["change"] else { return }
        runtime.runner.perform(
            change,
            event: "change",
            at: path.description,
            locals: locals,
            in: session,
            isUserAction: false
        )
    }

    /// The entry `value` gives for a property of `type`; nil when it has none. Text a formula computes holds to the
    /// content rules, as every string value does, so no control character or bidi override reaches a view.
    func entry(_ value: PropertyValue, as type: ValueType, locals: LocalScope) -> ResolvedProperties.Entry? {
        let types = runtime.types
        switch value {
        case .literal(let literal):
            guard type != .text, let read = ValueCoercion.read(literal, as: type, in: types), read != .null else {
                return nil
            }
            return .value(read)
        case .formula(let formula):
            guard let computed = evaluate(formula, locals: locals) else { return nil }
            if type == .text {
                if case .string(let text) = computed, ContentRules.isValidString(text) { return .text(text) }
                return nil
            }
            guard let fitted = ValueCoercion.coerce(computed, to: type, in: types), fitted != .null else { return nil }
            return .value(fitted)
        case .localized(let words):
            return self.words(words, locals: locals).map(ResolvedProperties.Entry.text)
        case .verbatim(let text):
            return .text(text)
        case .binding(let path):
            return state(at: path).map { .binding(path, $0) }
        }
    }

    /// The entry `value` gives as it's computed, unchecked against a type: for `ForEach`'s items, a list of any type.
    private func rawEntry(_ value: PropertyValue, locals: LocalScope) -> ResolvedProperties.Entry? {
        guard case .formula(let formula) = value, case .list(let items)? = evaluate(formula, locals: locals) else {
            return nil
        }
        return .value(.list(items))
    }

    /// What the node's adapter may ask the renderer to do.
    private func actions(
        for node: Node,
        schema: ComponentSchema,
        at path: JSONPointer,
        locals: LocalScope
    ) -> NodeActions {
        let context = self
        return NodeActions(
            perform: { event in
                guard let declared = schema.events.first(where: { $0.name == event }),
                      let list = node.events[event] else { return }
                context.runtime.runner.perform(
                    list,
                    event: event.rawValue,
                    at: path.description,
                    locals: locals,
                    in: context.session,
                    isUserAction: declared.isUserAction
                )
            },
            slot: { name in
                guard let slot = node.slots[name] else { return nil }
                return AnyView(NodeView(
                    node: slot,
                    path: path.appending("slots").appending(name.rawValue),
                    locals: locals,
                    context: context
                ))
            },
            children: {
                AnyView(ChildrenView(nodes: node.children, path: path, locals: locals, context: context))
            },
            accessibilityAction: { index in
                guard node.accessibility.actions.indices.contains(index) else { return nil }
                return context.runtime.runner.perform(
                    node.accessibility.actions[index].actions,
                    event: "a11y.\(index)",
                    at: path.description,
                    locals: locals,
                    in: context.session,
                    isUserAction: true
                )
            }
        )
    }

    /// The node's modifiers and accessibility, resolved.
    func resolveModifiers(of node: Node, locals: LocalScope) -> ResolvedModifiers {
        let given = node.modifiers
        var modifiers = ResolvedModifiers()
        modifiers.padding = given.padding
        modifiers.frame = given.frame
        modifiers.scrim = given.legibilityScrim
        modifiers.isPrivacySensitive = given.isPrivacySensitive ?? false
        // A guard whose formula has no value fails closed: disabled and concealed, never skeleton.
        modifiers.isDisabled = flag(given.disabled, locals: locals, whenUnavailable: true)
        modifiers.isConcealed = flag(given.concealed, locals: locals, whenUnavailable: true)
        modifiers.isSkeleton = flag(given.skeleton, locals: locals, whenUnavailable: false)
        if let surface = given.surface {
            let name: String? = switch surface {
            case .literal(.string(let name)): name
            case .formula(let formula):
                if case .string(let name)? = evaluate(formula, locals: locals) { name } else { nil }
            default: nil
            }
            modifiers.surface = name.flatMap(Self.surfaceRole(named:))
        }
        let accessibility = node.accessibility
        modifiers.label = accessibility.label.flatMap { text($0, locals: locals) }
        modifiers.hint = accessibility.hint.flatMap { text($0, locals: locals) }
        modifiers.value = accessibility.value.flatMap { text($0, locals: locals) }
        modifiers.isHidden = accessibility.isHidden
        modifiers.isHeader = accessibility.isHeader
        modifiers.combinesChildren = accessibility.combinesChildren
        modifiers.element = if accessibility.combinesChildren {
            .combined
        } else if StandardComponent(node.type)?.isLayout == true, modifiers.label != nil {
            .contained
        } else {
            .own
        }
        modifiers.sortPriority = accessibility.sortPriority
        modifiers.actionNames = accessibility.actions.map { text($0.name, locals: locals) ?? "" }
        return modifiers
    }

    /// The NamusKitUI surface role a definition names.
    static func surfaceRole(named name: String) -> SurfaceRole? {
        switch name {
        case "background": .background
        case "card": .card
        case "field": .field
        case "chip": .chip
        case "bar": .bar
        case "floatingControl": .floatingControl
        case "sheet": .sheet
        case "menu": .menu
        case "overlayOnMedia": .overlayOnMedia
        case "outgoingBubble": .outgoingBubble
        case "incomingBubble": .incomingBubble
        default: nil
        }
    }

    // MARK: Built-in nodes

    /// What a `ForEach` node draws: its rows, keyed by its `key` formula, and how many items it dropped (those whose
    /// key has no value, repeats a key already drawn, or falls past the rows a list may draw), or its fallback when it
    /// dropped every one.
    ///
    /// Once the list holds as many rows as it may draw, the items left are counted as dropped without computing their
    /// keys, so a list far past the limit costs no more to draw than one at it.
    package func forEachContent(of node: ResolvedNode) -> ForEachContent {
        guard let items = node.properties.list("items") else { return .rows([], dropped: 0) }
        let name = Self.elementName(of: node.node)
        let isSensitive = node.node.properties["items"].map { self.isSensitive($0, locals: node.locals) } ?? false
        guard case .formula(let keyFormula)? = node.node.properties["key"] else {
            return ForEachContent(keeping: [], dropping: items.count)
        }
        var rows: [ForEachRow] = []
        var seen: Set<String> = []
        var dropped = 0
        let limit = runtime.configuration.limits.rowsPerList
        for (index, item) in items.enumerated() {
            guard rows.count < limit else {
                dropped += items.count - index
                break
            }
            var locals = node.locals
            locals.elements[name] = item
            locals.index = index
            // The element and its place are as sensitive as the list, whatever an enclosing list bound to the names.
            for bound in [name.rawValue, "index"] {
                if isSensitive { locals.sensitiveNames.insert(bound) } else { locals.sensitiveNames.remove(bound) }
            }
            let key: String? = switch evaluate(keyFormula, locals: locals) {
            case .string(let text)?: "s:" + text
            case .integer(let whole)?: "i:\(whole)"
            default: nil
            }
            guard let key, seen.insert(key).inserted else {
                dropped += 1
                continue
            }
            locals.rowKeys.append(key)
            rows.append(ForEachRow(id: key, locals: locals))
        }
        return ForEachContent(keeping: rows, dropping: dropped)
    }

    /// The name a `ForEach` binds each element to: its `as`, or `item`.
    static func elementName(of node: Node) -> Identifier {
        if case .literal(.string(let name))? = node.properties["as"], let identifier = Identifier(rawValue: name) {
            return identifier
        }
        return "item"
    }

    /// The source a `DataPhase` node switches on, and its cell; nil outside a screen or for a source it doesn't name.
    package func source(of node: Node) -> (name: Identifier, cell: SourceCell)? {
        guard case .literal(.string(let text))? = node.properties["data"], let name = Identifier(rawValue: text),
              let cell = session?.sources[name] else { return nil }
        return (name, cell)
    }

    /// The fragment a `Fragment` node inserts and the scope its tree is drawn in; a fallback reason when it can't be.
    package func fragment(of node: Node, locals: LocalScope) -> FragmentResolution {
        guard case .literal(.string(let text))? = node.properties["fragment"], let id = Identifier(rawValue: text),
              let fragment = runtime.app.fragments[id] else {
            return .unavailable(.propertyUnavailable("fragment"))
        }
        var inner = LocalScope()
        inner.rowKeys = locals.rowKeys
        var parameters: [Identifier: Value] = [:]
        for (name, type) in fragment.parameters {
            let given = node.properties[name]
            let value = given.flatMap { entry($0, as: type, locals: locals) }
            switch value {
            case .value(let value)?, .binding(_, let value)?:
                parameters[name] = value
            case .text(let text)?:
                parameters[name] = .string(text)
            case nil:
                guard type.isOptional else { return .unavailable(.propertyUnavailable(name)) }
                parameters[name] = .null
            }
            if let given, isSensitive(given, locals: locals) { inner.sensitiveNames.insert("params." + name.rawValue) }
        }
        inner.fragmentParameters = parameters
        return .fragment(fragment, inner)
    }
}
