import NamusKitCore
import SwiftUI

/// Reasons a bar's actions can't be taken, under its row: the kit's list of reasons, clipped to the height it's given,
/// so the bar can give the leading actions' none while they're in their menu, where each is its item's subtitle.
struct ActionBarReasonList: View {
    private let reasons: [ActionBarReason]

    /// The list of `reasons`.
    init(_ reasons: [ActionBarReason]) {
        self.reasons = reasons
    }

    var body: some View {
        DisabledReasonList(reasons)
            .frame(minHeight: 0, alignment: .top)
            .clipped()
    }
}

/// Why one of a bar's actions can't be taken, known by the action's place in the bar.
typealias ActionBarReason = DisabledReason<ActionBarPlace>

/// Where an action sits in a bar: its identity, as a value with no identity of its own.
enum ActionBarPlace: Hashable {
    /// The leading action at this place among them, from 0.
    case leading(Int)
    /// The secondary action.
    case secondary
    /// The primary action.
    case primary
}

extension DisabledReason where ID == ActionBarPlace {
    /// The reasons of the leading actions, in their order.
    static func leading(_ actions: [BarAction]) -> [ActionBarReason] {
        actions.enumerated().compactMap { place, action in
            action.disabledReason.map { ActionBarReason(id: .leading(place), words: $0) }
        }
    }

    /// The reasons of `secondary` and `primary`, in the order VoiceOver reads them; the app's own primary view, nil
    /// here, says its own.
    static func buttons(secondary: BarAction?, primary: BarAction?) -> [ActionBarReason] {
        [(ActionBarPlace.secondary, secondary), (ActionBarPlace.primary, primary)].compactMap { place, action in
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
