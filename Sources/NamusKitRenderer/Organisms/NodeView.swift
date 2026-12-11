import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Draws one node: nothing when its `if` is false, its component with its modifiers applied, or its fallback.
///
/// The body only reads: it resolves the node against the state, data and environment cells its formulas read, so it
/// draws again when one of those changes and at no other time. Logs and events happen in `onAppear` and `onChange`,
/// never in the body.
struct NodeView: View {
    let node: Node
    let path: JSONPointer
    let locals: LocalScope
    let context: ScreenContext

    var body: some View {
        switch context.resolve(node, at: path, locals: locals) {
        case .hidden:
            EmptyView()
        case .component(let resolved, let modifiers):
            ComponentView(node: resolved, context: context)
                .modifier(NodeModifiers(modifiers: modifiers, node: resolved))
        case .fallback(let reason, let fallback):
            FallbackView(reason: reason, fallback: fallback, path: path, locals: locals, context: context)
        }
    }
}

/// Draws a node's children in order, each at its place under `path`.
struct ChildrenView: View {
    let nodes: [Node]
    let path: JSONPointer
    let locals: LocalScope
    let context: ScreenContext

    var body: some View {
        ForEach(nodes.indices, id: \.self) { index in
            NodeView(
                node: nodes[index],
                path: path.appending("children").appending(index),
                locals: locals,
                context: context
            )
        }
    }
}

/// Draws a resolved node's component: a standard one, the language's own, or an adapter the app added.
struct ComponentView: View {
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        if let standard = StandardComponent(node.type) {
            StandardComponentView(component: standard, node: node, context: context)
        } else if node.type == .forEach {
            ForEachView(node: node, context: context)
        } else if node.type == .dataPhase {
            DataPhaseView(node: node, context: context)
        } else if node.type == .fragment {
            FragmentView(node: node, context: context)
        } else if let adapter = context.runtime.configuration.adapters.adapter(for: node.type) {
            adapter.makeView(node)
        }
    }
}

/// What a node's fallback reason reads as: the neutral placeholder, unless the node names a fallback of its own.
///
/// It writes at warning under "renderer.nodes" once each time it appears: the reason's kind and the node's path, never
/// a value.
struct FallbackView: View {
    let reason: FallbackReason
    let fallback: Node?
    let path: JSONPointer
    let locals: LocalScope
    let context: ScreenContext

    var body: some View {
        Group {
            if let fallback {
                NodeView(node: fallback, path: path.appending("fallback"), locals: locals, context: context)
            } else {
                NeutralPlaceholder()
            }
        }
        .onAppear { context.reportFallback(reason, at: path) }
    }
}

/// The renderer's neutral placeholder for a node it can't draw: an empty image well and the words "Couldn't show
/// this", which keep the layout and tell VoiceOver something is missing.
struct NeutralPlaceholder: View {
    var body: some View {
        ImagePlaceholder(.failed, accessibilityLabel: Text(RendererStrings.couldNotShow))
            .frame(minWidth: 44, minHeight: 44)
    }
}

/// Applies a node's resolved modifiers and accessibility around what its component draws, the same way for every
/// component, and runs the node's `appear` event.
struct NodeModifiers: ViewModifier {
    let modifiers: ResolvedModifiers
    let node: ResolvedNode

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        content
            .padding(edges, length)
            .frame(
                maxWidth: modifiers.frame?.width == .fill ? .infinity : nil,
                maxHeight: modifiers.frame?.height == .fill ? .infinity : nil,
                alignment: alignment
            )
            .modifier(SurfaceModifier(role: modifiers.surface))
            .modifier(ScrimModifier(edge: modifiers.scrim))
            .skeleton(modifiers.isSkeleton)
            .concealed(modifiers.isConcealed, label: Text(modifiers.label ?? ""))
            .disabled(modifiers.isDisabled)
            .privacySensitive(modifiers.isPrivacySensitive)
            .modifier(AccessibilityModifier(modifiers: modifiers, node: node))
            .onAppear { node.perform("appear") }
    }

    private var edges: Edge.Set {
        switch modifiers.padding {
        case nil: []
        case .all?: .all
        case .edges(let given, _)?:
            given.reduce(into: Edge.Set()) { set, edge in
                switch edge {
                case .top: set.insert(.top)
                case .bottom: set.insert(.bottom)
                case .leading: set.insert(.leading)
                case .trailing: set.insert(.trailing)
                case .horizontal: set.formUnion(.horizontal)
                case .vertical: set.formUnion(.vertical)
                }
            }
        }
    }

    private var length: CGFloat {
        switch modifiers.padding {
        case nil: 0
        case .all(let spacing)?, .edges(_, let spacing)?: theme.spacing[keyPath: SpacingNames.keyPath(spacing)]
        }
    }

    private var alignment: Alignment {
        switch modifiers.frame?.alignment {
        case .leading?: .leading
        case .trailing?: .trailing
        case .top?: .top
        case .bottom?: .bottom
        case .center?, nil: .center
        }
    }
}

/// Puts a node on its surface role, when it names one.
private struct SurfaceModifier: ViewModifier {
    let role: SurfaceRole?

    func body(content: Content) -> some View {
        if let role { content.surface(role) } else { content }
    }
}

/// Darkens one edge behind text over media, when the node asks.
private struct ScrimModifier: ViewModifier {
    let edge: Node.Modifiers.ScrimEdge?

    func body(content: Content) -> some View {
        switch edge {
        case .top?: content.legibilityScrim(edge: .top)
        case .bottom?: content.legibilityScrim(edge: .bottom)
        case nil: content
        }
    }
}

/// What VoiceOver reads and offers for a node: its label, hint and value, whether it's hidden or a header, how it
/// groups, its order, and its named actions.
///
/// A node makes an element of its own only when it asks (``AccessibilityElement``): otherwise what it says goes on
/// what its component draws, so a button's label and actions, and a text's header trait, are on the element VoiceOver
/// focuses. Each part applies only when the node gives it, so a component's own label, order, hidden decorations and
/// actions stay where the node says nothing.
private struct AccessibilityModifier: ViewModifier {
    let modifiers: ResolvedModifiers
    let node: ResolvedNode

    func body(content: Content) -> some View {
        switch modifiers.element {
        case .own:
            describe(content)
        case .combined:
            describe(content.accessibilityElement(children: .combine))
        case .contained:
            describe(content.accessibilityElement(children: .contain))
        }
    }

    private func describe(_ content: some View) -> some View {
        content
            .modifier(OptionalLabel(label: modifiers.label, hint: modifiers.hint, value: modifiers.value))
            .modifier(OptionalTraits(
                isHidden: modifiers.isHidden,
                isHeader: modifiers.isHeader,
                sortPriority: modifiers.sortPriority
            ))
            .modifier(OptionalActions(names: modifiers.actionNames, node: node))
    }
}

/// Hides an element, marks it a header and orders it only where the node says so, so a component's own order and the
/// parts it hides as decorative stay where the node gives none.
private struct OptionalTraits: ViewModifier {
    let isHidden: Bool
    let isHeader: Bool
    let sortPriority: Int?

    func body(content: Content) -> some View {
        let marked = content
            .accessibilityHidden(true, isEnabled: isHidden)
            .accessibilityAddTraits(isHeader ? .isHeader : [])
        if let sortPriority {
            marked.accessibilitySortPriority(Double(sortPriority))
        } else {
            marked
        }
    }
}

/// Offers the node's named actions, only when it names some, so a component's own actions stay otherwise.
private struct OptionalActions: ViewModifier {
    let names: [String]
    let node: ResolvedNode

    func body(content: Content) -> some View {
        if names.isEmpty {
            content
        } else {
            content.accessibilityActions {
                ForEach(names.indices, id: \.self) { index in
                    Button(names[index]) {
                        node.performAccessibilityAction(at: index)
                    }
                }
            }
        }
    }
}

/// Sets a label, hint and value only where the node gives one, so a component's own stay where it gives none.
private struct OptionalLabel: ViewModifier {
    let label: String?
    let hint: String?
    let value: String?

    func body(content: Content) -> some View {
        content
            .accessibilityLabel(label.map(Text.init) ?? Text(""), isEnabled: label != nil)
            .accessibilityHint(hint.map(Text.init) ?? Text(""), isEnabled: hint != nil)
            .accessibilityValue(value.map(Text.init) ?? Text(""), isEnabled: value != nil)
    }
}

/// The NamusKitUI spacing each of the language's spacing names reads.
enum SpacingNames {
    /// The key path of `spacing` in NamusKitUI's spacing scale.
    static func keyPath(_ spacing: Node.Modifiers.Spacing) -> KeyPath<Spacing, CGFloat> {
        switch spacing {
        case .xxSmall: \.xxSmall
        case .xSmall: \.xSmall
        case .small: \.small
        case .medium: \.medium
        case .large: \.large
        case .xLarge: \.xLarge
        case .xxLarge: \.xxLarge
        case .xxxLarge: \.xxxLarge
        }
    }

    /// The key path of the spacing a component's `spacing` property names; nil when it names none.
    static func keyPath(named name: String?) -> KeyPath<Spacing, CGFloat>? {
        name.flatMap(Node.Modifiers.Spacing.init(rawValue:)).map(keyPath)
    }
}
