import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Draws a `ForEach`: its `content` slot once per row, each row told apart by its key.
///
/// Rows whose key has no value, repeats one already drawn, or falls past the rows a list may draw are dropped; it
/// writes how many at warning under "renderer.nodes", by the node's path, at most once per the limits'
/// `repeatedLogInterval`, each time the count changes. A list whose every row was dropped draws the node's fallback,
/// so the person sees that something is missing and the drop is still reported.
struct ForEachView: View {
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        let result = context.rows(of: node)
        if let content = node.node.slots["content"] {
            if result.rows.isEmpty, result.dropped > 0 {
                FallbackView(
                    reason: .propertyUnavailable("key"),
                    fallback: node.node.fallback,
                    path: node.path,
                    locals: node.locals,
                    context: context
                )
                .modifier(DroppedRowsReport(count: result.dropped, path: node.path, context: context))
            } else {
                let first = result.rows.first?.id
                ForEach(result.rows) { row in
                    NodeView(
                        node: content,
                        path: node.path.appending("slots").appending("content"),
                        locals: row.locals,
                        context: context
                    )
                    .modifier(DroppedRowsReport(
                        count: row.id == first ? result.dropped : 0,
                        path: node.path,
                        context: context
                    ))
                }
            }
        }
    }
}

/// Reports a `ForEach`'s dropped rows when its view first shows and whenever the count changes, from the one view that
/// carries the count.
private struct DroppedRowsReport: ViewModifier {
    let count: Int
    let path: JSONPointer
    let context: ScreenContext

    func body(content: Content) -> some View {
        content.onChange(of: count, initial: true) { _, count in
            context.reportDroppedRows(count, at: path)
        }
    }
}

/// Draws a `DataPhase`: the slot for its source's phase now.
///
/// A phase whose slot the node leaves out falls back (``slotNames(for:)``): `loading` to a progress view, `empty` to
/// `loaded`, and `failed` to the renderer's own words with Try Again.
struct DataPhaseView: View {
    let node: ResolvedNode
    let context: ScreenContext

    /// The slots a phase draws, the first the node fills winning; when it fills none, `loading` draws a progress view,
    /// `failed` the renderer's own words with Try Again, and the others nothing.
    static func slotNames(for phase: DataSourceState.Phase) -> [Identifier] {
        switch phase {
        case .loading: ["loading"]
        case .loaded: ["loaded"]
        case .empty: ["empty", "loaded"]
        case .failed: ["failed"]
        }
    }

    var body: some View {
        if let source = context.source(of: node.node), let session = context.session {
            let phase = source.cell.state.phase
            if let filled = Self.slotNames(for: phase).lazy.compactMap({ slot($0) }).first {
                filled
            } else {
                switch phase {
                case .loading:
                    ProgressView()
                case .loaded, .empty:
                    EmptyView()
                case .failed:
                    EmptyState(
                        Text(RendererStrings.failed),
                        systemImage: "exclamationmark.triangle"
                    ) {
                        Button(RendererStrings.tryAgain) { context.runtime.runner.retry(source.name, in: session) }
                            .buttonStyle(.secondary)
                    }
                }
            }
        } else {
            FallbackView(
                reason: .propertyUnavailable("data"),
                fallback: node.node.fallback,
                path: node.path,
                locals: node.locals,
                context: context
            )
        }
    }

    /// The node's slot `name`, drawn; nil when it fills none.
    private func slot(_ name: Identifier) -> AnyView? {
        guard let slot = node.node.slots[name] else { return nil }
        return AnyView(NodeView(
            node: slot,
            path: node.path.appending("slots").appending(name.rawValue),
            locals: node.locals,
            context: context
        ))
    }
}

/// Draws a `Fragment`: the fragment's tree, in a scope holding only the parameters the node passes.
struct FragmentView: View {
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        switch context.fragment(of: node.node, locals: node.locals) {
        case .fragment(let fragment, let scope):
            NodeView(node: fragment.body, path: node.path.appending("fragment"), locals: scope, context: context)
        case .unavailable(let reason):
            FallbackView(
                reason: reason,
                fallback: node.node.fallback,
                path: node.path,
                locals: node.locals,
                context: context
            )
        }
    }
}
