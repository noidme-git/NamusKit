import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Draws one of the renderer's standard components from its resolved node.
///
/// Each case is SwiftUI's view or NamusKitUI's, given the node's properties as its initialiser's arguments. Children
/// and slots are drawn with their concrete views, so layout containers see each child, `ForEach` rows included.
struct StandardComponentView: View {
    let component: StandardComponent
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        switch component {
        case .vStack, .hStack, .zStack, .lazyVStack, .lazyVGrid, .scrollView, .list, .section, .spacer, .separator,
             .sideBySide, .flowStack:
            LayoutComponentView(component: component, node: node, context: context)
        case .text, .button, .toggle, .stepper, .textField, .picker, .progressView, .gauge:
            ControlComponentView(component: component, node: node, context: context)
        default:
            MarkComponentView(component: component, node: node, context: context)
        }
    }
}

extension ResolvedNode {
    /// The node's children, drawn in `context`.
    @MainActor
    func childrenView(in context: ScreenContext) -> ChildrenView {
        ChildrenView(nodes: node.children, path: path, locals: locals, context: context)
    }

    /// The node's slot `name`, drawn in `context`; nil when it fills none.
    @MainActor
    func slotView(_ name: Identifier, in context: ScreenContext) -> NodeView? {
        guard let slot = node.slots[name] else { return nil }
        let place = path.appending("slots").appending(name.rawValue)
        return NodeView(node: slot, path: place, locals: locals, context: context)
    }

    /// The spacing the node's `spacing` property names; nil for the container's own.
    func spacing(in theme: ResolvedTheme) -> CGFloat? {
        SpacingNames.keyPath(named: properties.string("spacing")).map { theme.spacing[keyPath: $0] }
    }
}

/// The layout components: stacks, grids, scroll views, lists and spacing.
struct LayoutComponentView: View {
    let component: StandardComponent
    let node: ResolvedNode
    let context: ScreenContext

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let properties = node.properties
        switch component {
        case .vStack:
            VStack(alignment: horizontalAlignment, spacing: spacing) { children }
        case .lazyVStack:
            LazyVStack(alignment: horizontalAlignment, spacing: spacing) { children }
        case .hStack:
            HStack(alignment: StandardValues.verticalAlignment(properties.string("alignment")), spacing: spacing) {
                children
            }
        case .zStack:
            ZStack(alignment: StandardValues.alignment(properties.string("alignment"))) { children }
        case .lazyVGrid:
            let count = min(max(properties.integer("columns") ?? 2, 1), 6)
            LazyVGrid(
                columns: Array(repeating: GridItem(.flexible(), spacing: spacing), count: count),
                spacing: spacing
            ) {
                children
            }
        case .scrollView:
            ScrollView(StandardValues.axis(properties.string("axis")) == .horizontal ? .horizontal : .vertical) {
                children
            }
            .defaultScrollAnchor(StandardValues.scrollAnchor(properties.string("anchor")))
        case .list:
            List { children }
        case .section:
            Section {
                children
            } header: {
                if let header = properties.text("header") { Text(header) }
            } footer: {
                if let footer = properties.text("footer") { Text(footer) }
            }
        case .spacer:
            Spacer(minLength: 0)
        case .separator:
            Separator()
        case .sideBySide:
            if theme.stacksContent {
                VStack(alignment: .leading, spacing: spacing) { children }
            } else {
                HStack(alignment: .top, spacing: spacing) { children }
            }
        case .flowStack:
            FlowStack(
                alignment: StandardValues.horizontalAlignment(properties.string("alignment")),
                spacing: SpacingNames.keyPath(named: properties.string("spacing")) ?? \.small
            ) {
                children
            }
        default:
            EmptyView()
        }
    }

    private var spacing: CGFloat? { node.spacing(in: theme) }

    private var horizontalAlignment: HorizontalAlignment {
        StandardValues.horizontalAlignment(node.properties.string("alignment"))
    }

    private var children: ChildrenView { node.childrenView(in: context) }
}
