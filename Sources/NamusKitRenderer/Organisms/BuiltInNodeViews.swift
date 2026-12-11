import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Draws a `ForEach`: its `content` slot once per row, each row told apart by its key.
///
/// Rows whose key has no value, repeats one already drawn, or falls past the rows a list may draw are dropped; it
/// writes how many at warning under "renderer.nodes", by the node's path, at most once a minute.
struct ForEachView: View {
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        let result = context.rows(of: node)
        if let content = node.node.slots["content"] {
            ForEach(result.rows) { row in
                NodeView(
                    node: content,
                    path: node.path.appending("slots").appending("content"),
                    locals: row.locals,
                    context: context
                )
            }
            .onAppear { report(dropped: result.dropped) }
        }
    }

    private func report(dropped: Int) {
        guard dropped > 0 else { return }
        let key = "rows|\(context.session?.instance.id.uuidString ?? "")|\(node.path)"
        guard context.runtime.throttle.allows(key) else { return }
        var log = context.runtime.configuration.log
        log.category = "renderer.nodes"
        log.warning(
            "Dropped \(dropped) row(s) of \(public: node.path.description): no key, a repeated key, or too many"
        )
    }
}

/// Draws a `DataPhase`: the slot for its source's phase now.
///
/// A phase whose slot the node leaves out falls back: `loading` to a progress view, `empty` to `loaded`, and
/// `failed` to the renderer's own words with Try Again.
struct DataPhaseView: View {
    let node: ResolvedNode
    let context: ScreenContext

    var body: some View {
        if let source = context.source(of: node.node), let session = context.session {
            switch source.cell.state.phase {
            case .loading:
                slot("loading") ?? AnyView(ProgressView())
            case .loaded:
                slot("loaded")
            case .empty:
                slot("empty") ?? slot("loaded")
            case .failed:
                slot("failed") ?? AnyView(
                    EmptyState(
                        Text(RendererStrings.failed),
                        systemImage: "exclamationmark.triangle"
                    ) {
                        Button(RendererStrings.tryAgain) { context.runtime.runner.retry(source.name, in: session) }
                            .buttonStyle(.secondary)
                    }
                )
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
