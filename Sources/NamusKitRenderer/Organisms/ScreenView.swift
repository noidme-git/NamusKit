import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Draws one screen instance: a definition's screen, or a native screen the app draws in Swift.
///
/// The body only looks the screen's session up: the runtime makes it when navigation reaches the screen, and lets it
/// go when the screen leaves every stack, so a screen still drawn while it slides away draws nothing rather than
/// starting a new session.
///
/// It writes at notice under "renderer.screens" each time a screen shows or hides, by the screen's identifier, never
/// its arguments.
struct ScreenHost: View {
    let instance: ScreenInstance
    let runtime: AppRuntime

    var body: some View {
        Group {
            if runtime.app.screens[instance.screen] != nil {
                if let session = runtime.existingSession(for: instance) {
                    ScreenView(session: session, runtime: runtime)
                }
            } else if let native = runtime.configuration.adapters.nativeScreen(instance.screen) {
                native.makeView(instance.arguments)
            } else {
                FallbackView(
                    reason: .nativeScreenUnavailable,
                    fallback: nil,
                    path: JSONPointer(tokens: ["screens", instance.screen.rawValue]),
                    locals: LocalScope(),
                    context: ScreenContext(runtime: runtime, session: nil)
                )
            }
        }
        .onAppear { runtime.noteScreen(instance, isShown: true) }
        .onDisappear { runtime.noteScreen(instance, isShown: false) }
    }
}

/// Draws a definition's screen: its title, toolbar, bottom bar, search, body and alerts, and runs its own events.
package struct ScreenView: View {
    let session: ScreenSession
    let runtime: AppRuntime

    /// The screen `session` holds, in `runtime`.
    package init(session: ScreenSession, runtime: AppRuntime) {
        self.session = session
        self.runtime = runtime
    }

    package var body: some View {
        if let definition = session.definition {
            let context = ScreenContext(runtime: runtime, session: session)
            NodeView(node: definition.body, path: JSONPointer(tokens: ["body"]), locals: LocalScope(), context: context)
                .navigationTitle(definition.title.flatMap { context.text($0, locals: LocalScope()) } ?? "")
                #if os(iOS)
                .navigationBarTitleDisplayMode(definition.titleDisplay == .inline ? .inline : .automatic)
                #endif
                .toolbar {
                    ForEach(definition.toolbar.indices, id: \.self) { index in
                        ToolbarItem(placement: Self.placement(definition.toolbar[index].placement)) {
                            NodeView(
                                node: definition.toolbar[index].item,
                                path: JSONPointer(tokens: ["toolbar", String(index), "item"]),
                                locals: LocalScope(),
                                context: context
                            )
                        }
                    }
                }
                .safeAreaInset(edge: .bottom) {
                    if let bar = definition.bottomBar {
                        NodeView(
                            node: bar,
                            path: JSONPointer(tokens: ["bottomBar"]),
                            locals: LocalScope(),
                            context: context
                        )
                    }
                }
                .modifier(SearchModifier(search: definition.search, context: context))
                .modifier(RefreshModifier(
                    isRefreshable: definition.events[.refresh] != nil,
                    session: session,
                    runtime: runtime
                ))
                .modifier(ScreenAlerts(session: session, context: context))
                .onAppear { runtime.runner.start(.appear, of: session) }
                .onDisappear { runtime.runner.start(.disappear, of: session) }
        }
    }

    static func placement(_ placement: ScreenDefinition.ToolbarPlacement) -> ToolbarItemPlacement {
        switch placement {
        case .primaryAction: .primaryAction
        case .secondaryAction: .secondaryAction
        case .cancellationAction: .cancellationAction
        case .confirmationAction: .confirmationAction
        case .principal: .principal
        }
    }
}

/// Makes the screen searchable, its text bound to the state the definition names.
private struct SearchModifier: ViewModifier {
    let search: ScreenDefinition.Search?
    let context: ScreenContext

    func body(content: Content) -> some View {
        if let search {
            let text = Binding<String>(
                get: { if case .string(let text)? = context.state(at: search.text) { text } else { "" } },
                set: { context.write(.string($0), at: search.text) }
            )
            content.searchable(text: text, prompt: Text(context.words(search.prompt, locals: LocalScope()) ?? ""))
        } else {
            content
        }
    }
}

/// Lets the person pull to refresh, when the screen runs something on `refresh`.
private struct RefreshModifier: ViewModifier {
    let isRefreshable: Bool
    let session: ScreenSession
    let runtime: AppRuntime

    func body(content: Content) -> some View {
        if isRefreshable {
            content.refreshable { await runtime.runner.run(.refresh, of: session) }
        } else {
            content
        }
    }
}

/// The screen's alerts and confirmation dialogs, the renderer's notices, and the question before a link leaves the
/// app.
private struct ScreenAlerts: ViewModifier {
    @Bindable var session: ScreenSession
    let context: ScreenContext

    func body(content: Content) -> some View {
        let shown = session.alert.flatMap { session.definition?.alerts[$0] }
        content
            .alert(
                title(of: shown),
                isPresented: presented(shown, style: .alert),
                presenting: shown
            ) { alert in
                options(of: alert)
            } message: { alert in
                message(of: alert)
            }
            .confirmationDialog(
                title(of: shown),
                isPresented: presented(shown, style: .confirmationDialog),
                titleVisibility: .visible,
                presenting: shown
            ) { alert in
                options(of: alert)
            } message: { alert in
                message(of: alert)
            }
            .alert(
                Text(session.notice == .unavailable ? RendererStrings.unavailable : RendererStrings.failed),
                isPresented: Binding(get: { session.notice != nil }, set: { if !$0 { session.notice = nil } })
            ) {
                Button(RendererStrings.done, role: .cancel) { session.notice = nil }
            }
            .alert(
                Text(RendererStrings.openLinkTitle),
                isPresented: Binding(
                    get: { session.pendingLink != nil },
                    set: { if !$0 { session.answerPendingLink(false) } }
                ),
                presenting: session.pendingLink
            ) { _ in
                Button(RendererStrings.open) { session.answerPendingLink(true) }
                Button(RendererStrings.cancel, role: .cancel) { session.answerPendingLink(false) }
            } message: { link in
                Text(RendererStrings.leavesApp(to: link.destination.host))
            }
    }

    private func title(of alert: ScreenDefinition.Alert?) -> Text {
        Text(alert.flatMap { context.text($0.title, locals: LocalScope()) } ?? "")
    }

    @ViewBuilder private func message(of alert: ScreenDefinition.Alert) -> some View {
        if let message = alert.message.flatMap({ context.text($0, locals: LocalScope()) }) { Text(message) }
    }

    @ViewBuilder private func options(of alert: ScreenDefinition.Alert) -> some View {
        ForEach(alert.options.indices, id: \.self) { index in
            let option = alert.options[index]
            Button(context.words(option.title, locals: LocalScope()) ?? "", role: Self.role(option.role)) {
                context.runtime.runner.choose(option, in: session)
            }
        }
    }

    private func presented(_ alert: ScreenDefinition.Alert?, style: ScreenDefinition.Alert.Style) -> Binding<Bool> {
        Binding(
            get: { alert?.style == style },
            set: { if !$0, alert?.style == style { session.alert = nil } }
        )
    }

    private static func role(_ role: ScreenDefinition.Alert.Role?) -> ButtonRole? {
        switch role {
        case .cancel?: .cancel
        case .destructive?: .destructive
        case nil: nil
        }
    }
}
