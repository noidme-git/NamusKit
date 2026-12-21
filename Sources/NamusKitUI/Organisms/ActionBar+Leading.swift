import NamusKitCore
import SwiftUI

/// A bar's leading actions, such as a shop's Store and Chat: each an icon button named by its title, or, where the
/// row has no room for them, too many of them show or one has no symbol, one menu holding them all, behind the kit's
/// ellipsis button, which VoiceOver calls "More actions". VoiceOver reads them first, as a group of their own. In the
/// menu, an action that can't be taken shows the app's reason as its item's subtitle.
struct ActionBarLeading: View {
    /// How the leading actions show.
    enum Shown: Hashable {
        /// Each an icon button: at most ``ActionBarLook/inlineLeadingLimit``, each with a symbol.
        case inline
        /// One menu holding them all.
        case menu
    }

    private let actions: [BarAction]
    private let shown: Shown

    @EnvironmentLog private var log

    /// The bar's leading `actions`, shown as `shown` says.
    init(_ actions: [BarAction], shown: Shown) {
        self.actions = actions
        self.shown = shown
    }

    var body: some View {
        HStack(spacing: 0) {
            switch shown {
            case .inline:
                // Two slots at most: an action's place is its identity, as the log writes it.
                if let first = actions.first {
                    icon(first)
                }
                if let second = actions.dropFirst().first {
                    icon(second)
                }
            case .menu:
                menu
            }
        }
        .viewAccessibility(ActionBarLook.leadingAccessibility)
    }

    /// `action` as an icon button named by its title, which writes its own taps; dimmed, with the app's reason as its
    /// hint, where it can't be taken.
    @ViewBuilder
    private func icon(_ action: BarAction) -> some View {
        if let systemImage = action.systemImage {
            IconButton(action.title, systemImage: systemImage, role: action.role, action: action.perform)
                .disabled(!action.isEnabled)
                .viewAccessibility(DisabledReasonLook.accessibility(action.disabledReason))
        }
    }

    /// The menu holding every leading action, behind the kit's ellipsis button.
    private var menu: some View {
        let log = log
        return OverflowMenu {
            ActionBarLeadingItems(actions) { place in
                ActionBarLook.chooseLeading(place.action, at: place.id, events: ActionBarEvents(log: log))
            }
        }
        .viewAccessibility(ActionBarLook.overflowAccessibility)
    }
}

/// The items of the menu holding a bar's leading actions: each by its title and symbol, dimmed where it can't be taken,
/// with the app's reason as its subtitle, which VoiceOver reads after its title. `choose` is what choosing one does.
struct ActionBarLeadingItems: View {
    private let actions: [BarAction]
    private let choose: @MainActor (ActionBarLeadingPlace) -> Void

    /// The items of `actions`, which `choose` runs.
    init(_ actions: [BarAction], choose: @escaping @MainActor (ActionBarLeadingPlace) -> Void) {
        self.actions = actions
        self.choose = choose
    }

    var body: some View {
        ForEach(ActionBarLeadingPlace.places(of: actions)) { place in
            MenuActionButton(
                place.action.title,
                systemImage: place.action.systemImage,
                role: place.action.role,
                reason: place.action.disabledReason
            ) {
                choose(place)
            }
            .disabled(!place.action.isEnabled)
        }
    }
}

/// A leading action and its place among the bar's leading actions: what identifies it in the menu, as a value with no
/// identity of its own, and what the log writes of a choice.
struct ActionBarLeadingPlace: Identifiable {
    /// The action's place, from 0.
    let id: Int
    /// The action.
    let action: BarAction

    /// Each of `actions` with its place.
    static func places(of actions: [BarAction]) -> [ActionBarLeadingPlace] {
        actions.enumerated().map { ActionBarLeadingPlace(id: $0.offset, action: $0.element) }
    }
}

extension ActionBarLook {
    /// The most leading actions a bar shows as icon buttons; more go in its menu.
    static let inlineLeadingLimit = 2

    /// What VoiceOver hears of the leading actions: a group of their own, read before the summary and the buttons.
    static let leadingAccessibility = ViewAccessibility(element: .container, sortPriority: 2)

    /// What VoiceOver hears of the menu holding the leading actions: "More actions", as a button.
    static let overflowAccessibility = ViewAccessibility(label: .words(.kit(overflowWords)))

    /// Whether `actions` can show as icon buttons, where the row has room: up to ``inlineLeadingLimit``, each with a
    /// symbol, since an icon button shows its symbol alone.
    static func showsLeadingInline(_ actions: [BarAction]) -> Bool {
        actions.count <= inlineLeadingLimit && actions.allSatisfy { $0.systemImage != nil }
    }

    /// What choosing `action`, the leading action at `place`, in the bar's menu does: writes its place to `events`,
    /// never its title, then runs it.
    static func chooseLeading(_ action: BarAction, at place: Int, events: ActionBarEvents) {
        events.overflowChosen(index: place)
        action.perform()
    }

    /// "More actions": what VoiceOver calls the button of the menu holding a bar's leading actions.
    static var overflowWords: LocalizedStringResource {
        LocalizedStringResource(
            "More actions",
            bundle: #bundle,
            comment: """
                What VoiceOver calls the button with an ellipsis at the start of a bar along the bottom of a screen, \
                which opens a menu of the actions the bar has no room to show, such as Store and Chat.
                """
        )
    }
}
