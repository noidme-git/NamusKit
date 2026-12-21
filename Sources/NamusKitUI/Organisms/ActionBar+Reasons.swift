import NamusKitCore
import SwiftUI

/// The reasons an action bar's actions can't be taken, under its row of summary and buttons: each as
/// ``SwiftUI/View/disabledReason(_:)`` writes one, from the bar's leading edge, in the order VoiceOver reads the
/// actions: the leading actions', the secondary's, then the primary's. VoiceOver hears each as its action's hint, so
/// the words drawn here are skipped.
struct ActionBarReasons: ViewModifier {
    /// Each reason, with the place of the action it explains.
    private let reasons: [ActionBarReason]

    @Environment(\.resolvedTheme) private var theme

    /// The reasons of the bar's `leading`, `secondary` and `primary` actions, where they have one; the app's own
    /// primary view, nil here, says its own.
    init(leading: [BarAction], secondary: BarAction?, primary: BarAction?) {
        reasons = ActionBarReason.all(leading: leading, secondary: secondary, primary: primary)
    }

    func body(content: Content) -> some View {
        VStack(alignment: .leading, spacing: DisabledReasonLook.spacing(in: theme)) {
            content
            ForEach(reasons) { reason in
                DisabledReasonText(reason.words)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
        }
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

    /// The reasons of `leading`, `secondary` and `primary`, in the order VoiceOver reads the actions.
    static func all(leading: [BarAction], secondary: BarAction?, primary: BarAction?) -> [ActionBarReason] {
        let leadingReasons = leading.enumerated().compactMap { place, action in
            action.disabledReason.map { ActionBarReason(id: .leading(place), words: $0) }
        }
        let others = [(Place.secondary, secondary), (Place.primary, primary)].compactMap { place, action in
            action?.disabledReason.map { ActionBarReason(id: place, words: $0) }
        }
        return leadingReasons + others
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
