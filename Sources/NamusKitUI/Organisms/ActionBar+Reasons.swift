import NamusKitCore
import SwiftUI

/// Reasons a bar's actions can't be taken, under its row: each as ``SwiftUI/View/disabledReason(_:)`` writes one,
/// from the bar's leading edge, in the order VoiceOver reads the actions. VoiceOver hears each as its action's hint, so
/// the words drawn here are skipped. Clipped to the height it's given, so the bar can give the leading actions' none
/// while they're in their menu, where each is its item's subtitle.
struct ActionBarReasonList: View {
    private let reasons: [ActionBarReason]

    @Environment(\.resolvedTheme) private var theme

    /// The list of `reasons`.
    init(_ reasons: [ActionBarReason]) {
        self.reasons = reasons
    }

    var body: some View {
        VStack(alignment: .leading, spacing: DisabledReasonLook.spacing(in: theme)) {
            ForEach(reasons) { reason in
                DisabledReasonText(reason.words)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
        .frame(minHeight: 0, alignment: .top)
        .clipped()
    }
}

/// Why one of a bar's actions can't be taken, and the action's place in the bar, which identifies it.
struct ActionBarReason: Identifiable {
    /// Where an action sits in a bar: its identity, as a value with no identity of its own.
    enum Place: Hashable {
        /// The leading action at this place among them, from 0.
        case leading(Int)
        /// The secondary action.
        case secondary
        /// The primary action.
        case primary
    }

    /// The action's place.
    let id: Place
    /// The app's words.
    let words: Text

    /// The reasons of the leading actions, in their order.
    static func leading(_ actions: [BarAction]) -> [ActionBarReason] {
        actions.enumerated().compactMap { place, action in
            action.disabledReason.map { ActionBarReason(id: .leading(place), words: $0) }
        }
    }

    /// The reasons of `secondary` and `primary`, in the order VoiceOver reads them; the app's own primary view, nil
    /// here, says its own.
    static func buttons(secondary: BarAction?, primary: BarAction?) -> [ActionBarReason] {
        [(Place.secondary, secondary), (Place.primary, primary)].compactMap { place, action in
            action?.disabledReason.map { ActionBarReason(id: place, words: $0) }
        }
    }
}

/// What a bar writes as its primary or secondary action shows disabled: as the bar appears, or as the action turns
/// disabled, with whether the app said why. On the bar itself, so a row it draws twice to see which fits writes once.
struct ActionBarDisabledLog: ViewModifier {
    /// The secondary action, if the bar has one.
    let secondary: BarAction?
    /// The primary action, where the bar draws it; nil for the app's own view.
    let primary: BarAction?

    @EnvironmentLog private var log

    func body(content: Content) -> some View {
        content
            .onAppear {
                let events = ActionBarEvents(log: log)
                if let secondary {
                    ActionBarLook.disabledShown(secondary, kind: .secondary, events: events)
                }
                if let primary {
                    ActionBarLook.disabledShown(primary, kind: .primary, events: events)
                }
            }
            .onChange(of: secondary?.isEnabled) {
                if let secondary {
                    ActionBarLook.disabledShown(secondary, kind: .secondary, events: ActionBarEvents(log: log))
                }
            }
            .onChange(of: primary?.isEnabled) {
                if let primary {
                    ActionBarLook.disabledShown(primary, kind: .primary, events: ActionBarEvents(log: log))
                }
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
