import NamusKitCore
import SwiftUI

/// The reasons an action bar's actions can't be taken, under its row of summary and buttons: each as
/// ``SwiftUI/View/disabledReason(_:)`` writes one, from the bar's leading edge, in the order VoiceOver reads the
/// actions. VoiceOver hears each as its action's hint, so the words drawn here are skipped.
struct ActionBarReasons: ViewModifier {
    /// The secondary action's reason, read before the primary's; nil where it has none, or there's no secondary.
    let secondary: Text?
    /// The primary action's reason; nil where it has none.
    let primary: Text?

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: DisabledReasonLook.spacing(in: theme)) {
            content
            if let secondary {
                DisabledReasonText(secondary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let primary {
                DisabledReasonText(primary)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
    }
}

/// What an action bar adds to the button of each of its actions: VoiceOver reads the app's reason the action can't be
/// taken as the button's hint, and the log hears each time the action shows disabled.
struct ActionBarDisabling: ViewModifier {
    /// The action the button takes.
    let action: BarAction
    /// Which of the bar's actions it is.
    let kind: ActionBarKind

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .viewAccessibility(DisabledReasonLook.accessibility(action.disabledReason))
            .onAppear {
                ActionBarLook.disabledShown(action, kind: kind, events: ActionBarEvents(log: log))
            }
            .onChange(of: action.isEnabled) {
                ActionBarLook.disabledShown(action, kind: kind, events: ActionBarEvents(log: log))
            }
    }
}

extension ActionBarLook {
    /// The bar showed `action`, its `kind` of action, as it appeared or as the action changed: written to `events`
    /// where the action can't be taken, with whether the app said why. Nothing where it can.
    static func disabledShown(_ action: BarAction, kind: ActionBarKind, events: ActionBarEvents) {
        guard !action.isEnabled else { return }
        events.disabledShown(kind, hasReason: action.disabledReason != nil)
    }
}
