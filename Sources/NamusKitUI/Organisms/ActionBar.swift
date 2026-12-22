import NamusKitCore
import SwiftUI

/// The bar along the bottom of a screen with its main action, such as "Buy now", "Checkout" or "Send request": a
/// summary at its leading edge, such as a price, and one or two buttons.
///
/// It's drawn on the theme's ``SurfaceRole/bar`` surface, with the theme's edge for a bar, across the screen's width;
/// put it in the screen's bottom safe area inset so content scrolls under it. Its surface reaches on into the safe area
/// below it, as the system's bars do, so nothing shows through under it above the home indicator. Its height is its
/// content's and its padding's, from ``ActionBarTokens``. The primary action is in the ``PrimaryButtonStyle``, the
/// secondary before it in the ``SecondaryButtonStyle``; with no summary, they share the bar's width. While the app
/// works on the primary action, `isLoading` shows a spinner in its button, which waits, and VoiceOver announces "In
/// progress". At accessibility text sizes the summary sits above the buttons. An action that can't be taken yet, such
/// as "Place order" before an address is chosen, is disabled on its own with `isEnabled`; `.disabled(_:)` on the bar
/// disables both. Where the app can say why, such as "Return window closed on 2 Dec", it gives the action that
/// `disabledReason`: the bar writes it under its buttons, from its leading edge, in the secondary text role.
///
/// Up to two `leading` actions, such as a shop's Store and Chat, sit before the summary as icon buttons named by their
/// titles; where the row has no room for them beside the summary and the buttons, or there are more, or one has no
/// symbol, they move into one menu behind an ellipsis. At accessibility text sizes they stay beside the summary, above
/// the buttons. The primary can be the app's own view, such as a button the system draws, which mustn't be restyled:
/// the bar gives it the height of its own buttons and the width it asks for, never less than its least, and nothing
/// else. The buttons keep their widths first; the summary takes the rest, and where the row is short it yields down to
/// half the row, then the secondary yields to the primary. The bar draws each part once, so the app's summary and
/// primary keep their state as the bar's width changes.
///
/// ```swift
/// .safeAreaInset(edge: .bottom) {
///     ActionBar(
///         isLoading: cart.isPlacingOrder,
///         primary: BarAction("Place order") { cart.placeOrder() },
///         secondary: BarAction("Save for later") { cart.save() }
///     ) {
///         PriceLabel(cart.total, caption: Text("Incl. of all taxes"))
///     }
/// }
/// ```
///
/// VoiceOver reads the leading actions first, by name, then the summary, as one element, then the actions as buttons,
/// the primary with "In progress" as its value while it loads, and an action disabled for a reason with the reason as
/// its hint, so the words under the bar are skipped; the menu of leading actions is "More actions", where an action
/// that can't be taken shows its reason as its item's subtitle, read after its title, and none shows under the bar;
/// the app's own primary reads as it reads itself. Voice Control answers to each button's title, and each shows the
/// theme's focus ring under a keyboard. The space inside it and between its parts come from ``ActionBarTokens``.
///
/// It writes to the log under "ui.action-bar": at info each tap on its primary or secondary action, and each leading
/// action chosen in its menu, by its place; at debug each time it starts or stops loading, and each time it shows its
/// primary or secondary action disabled, with whether the app said why. A leading action's icon button writes its own
/// taps under "ui.icon-button", and the app's own primary its own. Never its words, the reasons' or the summary's.
///
/// Don't put more than two actions in it: more choices belong in the screen. Don't use it for navigation between
/// sections: that's a tab bar.
///
/// - Made of: the theme's bar surface, the caller's summary, buttons in the ``PrimaryButtonStyle`` and
///   ``SecondaryButtonStyle`` with a `ProgressView`, ``IconButton``s and the kit's ellipsis button that opens a `Menu`
///   for the leading actions, and the reasons as ``SwiftUI/View/disabledReason(_:)`` writes them.
/// - Used by: ``FilterSheet``, ``PermissionPrompt`` and ``ReportForm`` (each with its one action), ``PreferenceForm``,
///   ``BidPanel``, with the auction's standing as its summary,
///   ``RequestActionBar``, and an app's product, cart, checkout and profile screens.
public struct ActionBar<Summary: View, Primary: View>: View {
    private let isLoading: Bool
    private let leading: [BarAction]
    private let primary: ActionBarPrimary<Primary>?
    private let secondary: BarAction?
    private let summaryAccessibility: ViewAccessibility
    private let summary: Summary

    /// The bar every initializer makes: its leading actions, its primary as the bar's button or the app's own view, or
    /// none for a kit bar that shows its summary alone for now, its secondary, and the summary VoiceOver hears as
    /// `summaryAccessibility` says.
    init(
        isLoading: Bool,
        leading: [BarAction],
        primary: ActionBarPrimary<Primary>?,
        secondary: BarAction?,
        summaryAccessibility: ViewAccessibility,
        summary: Summary
    ) {
        self.isLoading = isLoading
        self.leading = leading
        self.primary = primary
        self.secondary = secondary
        self.summaryAccessibility = summaryAccessibility
        self.summary = summary
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let metrics = ActionBarMetrics(theme.components.actionBar, in: theme)
        let hasSummary = Summary.self != EmptyView.self
        let leadingReasons = ActionBarReason.leading(leading)
        let reasons = ActionBarReason.buttons(secondary: secondary, primary: primary?.action)
        ActionBarLayout(
            spacing: metrics.spacing,
            reasonSpacing: DisabledReasonLook.spacing(in: theme),
            stacks: theme.stacksContent,
            leadingCanShowInline: ActionBarLook.showsLeadingInline(leading)
        ) {
            if !leading.isEmpty {
                leadingSlot
                    .actionBarPart(.leading)
            }
            if hasSummary {
                summaryView
                    .actionBarPart(.summary)
            }
            if let secondary {
                ActionBarButton(action: secondary, kind: .secondary, isLoading: false, fills: !hasSummary)
                    .viewAccessibility(DisabledReasonLook.accessibility(secondary.disabledReason))
                    .actionBarPart(.secondary)
            }
            if let primary {
                primaryView(primary, fills: !hasSummary)
                    .actionBarPart(.primary)
            }
            if !leadingReasons.isEmpty {
                ActionBarReasonList(leadingReasons)
                    .actionBarPart(.leadingReasons)
            }
            if !reasons.isEmpty {
                ActionBarReasonList(reasons)
                    .actionBarPart(.reasons)
            }
        }
        .padding(.vertical, metrics.padding.vertical)
        .padding(.horizontal, metrics.padding.horizontal)
        .frame(maxWidth: .infinity)
        .surface(.bar, extendingInto: .bottom)
        .viewAccessibility(ActionBarLook.accessibility)
        .modifier(ActionBarDisabledLog(secondary: secondary, primary: primary?.action))
        .onChange(of: isLoading) { _, isLoading in
            ActionBarLook.loadingChanged(
                isLoading,
                events: ActionBarEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
    }

    /// The leading actions: as icon buttons where the room the bar gives them holds them, else in their menu. Only
    /// this slot is drawn twice to see which fits; the summary and the buttons are drawn once.
    @ViewBuilder private var leadingSlot: some View {
        if ActionBarLook.showsLeadingInline(leading) {
            ViewThatFits(in: .horizontal) {
                ActionBarLeading(leading, shown: .inline)
                ActionBarLeading(leading, shown: .menu)
            }
        } else {
            ActionBarLeading(leading, shown: .menu)
        }
    }

    /// The `primary`: the bar's own button, filling its share of the bar where it has no summary, or the app's view.
    @ViewBuilder
    private func primaryView(_ primary: ActionBarPrimary<Primary>, fills: Bool) -> some View {
        switch primary {
        case .action(let action):
            ActionBarButton(action: action, kind: .primary, isLoading: isLoading, fills: fills)
                .viewAccessibility(DisabledReasonLook.accessibility(action.disabledReason))
        case .hosted(let hosted):
            ActionBarHostedPrimary(hosted)
        }
    }

    /// The summary at the bar's leading edge, read as one element before the buttons.
    private var summaryView: some View {
        summary
            .frame(maxWidth: .infinity, alignment: .leading)
            .viewAccessibility(summaryAccessibility)
    }
}

extension ActionBar where Primary == EmptyView {
    /// Creates an action bar with a summary.
    ///
    /// - Parameters:
    ///   - isLoading: Whether the app is working on the primary action: its button shows a spinner and waits.
    ///   - leading: Actions before the summary, such as Store and Chat, shown as icon buttons where there's room, or in
    ///     a menu; none by default.
    ///   - primary: The main action.
    ///   - secondary: Another action, before the main one; none by default.
    ///   - summary: What the actions are about, such as a price, at the bar's leading edge.
    public init(
        isLoading: Bool = false,
        leading: [BarAction] = [],
        primary: BarAction,
        secondary: BarAction? = nil,
        @ViewBuilder summary: () -> Summary
    ) {
        self.init(
            isLoading: isLoading,
            leading: leading,
            primary: .action(primary),
            secondary: secondary,
            summaryAccessibility: ActionBarLook.summaryAccessibility,
            summary: summary()
        )
    }

    /// Creates an action bar whose summary VoiceOver hears as `summaryAccessibility` says: for a kit bar whose summary
    /// holds controls of its own, such as a toggle, which must stay elements of their own. With no `primary`, the
    /// summary shows alone in the bar's chrome, as a bid panel's does once its auction has ended.
    init(
        isLoading: Bool,
        primary: BarAction?,
        secondary: BarAction?,
        summaryAccessibility: ViewAccessibility,
        @ViewBuilder summary: () -> Summary
    ) {
        self.init(
            isLoading: isLoading,
            leading: [],
            primary: primary.map { .action($0) },
            secondary: secondary,
            summaryAccessibility: summaryAccessibility,
            summary: summary()
        )
    }
}

extension ActionBar where Summary == EmptyView, Primary == EmptyView {
    /// Creates an action bar without a summary, whose buttons share its width.
    ///
    /// - Parameters:
    ///   - isLoading: Whether the app is working on the primary action: its button shows a spinner and waits.
    ///   - leading: Actions before the buttons, such as Store and Chat, shown as icon buttons where there's room, or in
    ///     a menu; none by default.
    ///   - primary: The main action.
    ///   - secondary: Another action, before the main one; none by default.
    public init(isLoading: Bool = false, leading: [BarAction] = [], primary: BarAction, secondary: BarAction? = nil) {
        self.init(isLoading: isLoading, leading: leading, primary: primary, secondary: secondary) { EmptyView() }
    }
}

/// Which of a bar's actions a button is.
enum ActionBarKind: Hashable, Sendable, CaseIterable {
    case primary
    case secondary
}

/// One of a bar's buttons, in its kind's style, with a spinner while it loads.
private struct ActionBarButton: View {
    let action: BarAction
    let kind: ActionBarKind
    let isLoading: Bool
    let fills: Bool

    @EnvironmentLog private var log

    var body: some View {
        let accessibility = ActionBarLook.buttonAccessibility(
            isLoading: isLoading,
            isEnabled: !ActionBarLook.isDisabled(action, isLoading: isLoading)
        )
        let button = Button(role: action.role, action: tap) {
            ZStack {
                Group {
                    if let systemImage = action.systemImage {
                        Label {
                            action.title
                        } icon: {
                            Icon(systemImage: systemImage, coloring: .inherited)
                        }
                    } else {
                        action.title
                    }
                }
                .opacity(isLoading ? 0 : 1)
                if isLoading {
                    ProgressView()
                }
            }
            .frame(maxWidth: fills ? .infinity : nil)
        }
        .disabled(ActionBarLook.isDisabled(action, isLoading: isLoading))
        .viewAccessibility(accessibility) { (_: ActionBarLook.Action) in
            tap()
        }
        switch kind {
        case .primary: button.buttonStyle(.primary)
        case .secondary: button.buttonStyle(.secondary)
        }
    }

    /// Writes the tap, then runs the app's action: what a tap and VoiceOver's activation do.
    private func tap() {
        ActionBarLook.tap(action, kind: kind, events: ActionBarEvents(log: log))
    }
}

/// What VoiceOver hears of an action bar, and what its taps and loading do.
enum ActionBarLook {
    /// What activating one of the bar's buttons asks of it.
    enum Action: Hashable, Sendable {
        /// Run the button's action, as a tap does.
        case tap
    }

    /// What VoiceOver hears of the bar: a group whose summary and buttons keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the summary: one element, read before the actions.
    static let summaryAccessibility = ViewAccessibility(element: .combined, sortPriority: 1)

    /// What VoiceOver hears of a button: its title, as the system reads a button, with "In progress" as its value
    /// while it loads. While it takes taps, activating it runs its action through the seam a tap goes through.
    static func buttonAccessibility(isLoading: Bool, isEnabled: Bool = true) -> ViewAccessibility {
        ViewAccessibility(
            value: isLoading ? InProgressAnnouncement.value : nil,
            activation: isEnabled && !isLoading ? ViewAccessibility.ActionValue(Action.tap) : nil
        )
    }

    /// Whether the button for `action` takes no taps: while the app works on it, or where it can't be taken yet.
    static func isDisabled(_ action: BarAction, isLoading: Bool) -> Bool {
        !action.isEnabled || isLoading
    }

    /// What a tap on `action`, the bar's `kind` of action, does: writes it to `events`, then runs it.
    static func tap(_ action: BarAction, kind: ActionBarKind, events: ActionBarEvents) {
        events.tapped(kind)
        action.perform()
    }

    /// The bar started or stopped loading: written to `events`, and announced in `locale` through `announcer` as it
    /// starts.
    @MainActor
    static func loadingChanged(
        _ isLoading: Bool,
        events: ActionBarEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        events.loading(isLoading)
        guard isLoading else { return }
        InProgressAnnouncement.announce(in: locale, through: announcer)
    }
}

/// What an action bar writes to the log, under "ui.action-bar": taps on its actions, the leading actions chosen in its
/// menu, its loading, and the actions it shows disabled.
struct ActionBarEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.action-bar"

    /// Events written to `log`, under the action bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the bar's `kind` of action.
    func tapped(_ kind: ActionBarKind) {
        switch kind {
        case .primary: log.info("primaryTapped")
        case .secondary: log.info("secondaryTapped")
        }
    }

    /// The bar started or stopped loading.
    func loading(_ isLoading: Bool) {
        log.debug("loading isOn=\(isLoading)")
    }

    /// The bar shows its `kind` of action disabled, as it appears or as the action turns disabled, and whether the app
    /// said why. Never the reason's words.
    func disabledShown(_ kind: ActionBarKind, hasReason: Bool) {
        log.debug("disabledShown kind=\(name: kind) hasReason=\(hasReason)")
    }

    /// A person chose the leading action at `index`, its place among them, in the bar's menu. Never its title.
    func overflowChosen(index: Int) {
        log.info("overflowChosen index=\(index)")
    }
}

#Preview("Action bar") {
    ThemesPreview {
        VStack(spacing: 12) {
            ActionBar(primary: BarAction(String("Buy now")) {}, secondary: BarAction(String("Add to cart")) {}) {
                Text(verbatim: "₹499").textRole(.price)
            }
            ActionBar(isLoading: true, primary: BarAction(String("Send request")) {})
        }
        .frame(width: 320)
    }
}
