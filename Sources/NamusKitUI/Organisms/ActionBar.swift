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
/// VoiceOver reads the summary first, as one element, then the actions as buttons, the primary with "In progress" as
/// its value while it loads, and an action disabled for a reason with the reason as its hint, so the words under the
/// bar are skipped; Voice Control answers to each button's title, and each shows the theme's focus ring under a
/// keyboard. The space inside it and between its parts come from ``ActionBarTokens``.
///
/// It writes to the log under "ui.action-bar": at info each tap on its primary or secondary action, and at debug each
/// time it starts or stops loading, and each time it shows an action disabled, with whether the app said why. Never
/// its words, the reasons' or the summary's.
///
/// Don't put more than two actions in it: more choices belong in the screen. Don't use it for navigation between
/// sections: that's a tab bar.
///
/// - Made of: the theme's bar surface, the caller's summary, buttons in the ``PrimaryButtonStyle`` and
///   ``SecondaryButtonStyle`` with a `ProgressView`, and the reasons as ``SwiftUI/View/disabledReason(_:)`` writes
///   them.
/// - Used by: ``FilterSheet``, ``PermissionPrompt`` and ``ReportForm`` (each with its one action), ``PreferenceForm``,
///   ``RequestActionBar``, and an app's product, cart, checkout and profile screens.
public struct ActionBar<Summary: View>: View {
    private let isLoading: Bool
    private let primary: BarAction
    private let secondary: BarAction?
    private let summaryAccessibility: ViewAccessibility
    private let summary: Summary

    /// Creates an action bar with a summary.
    ///
    /// - Parameters:
    ///   - isLoading: Whether the app is working on the primary action: its button shows a spinner and waits.
    ///   - primary: The main action.
    ///   - secondary: Another action, before the main one; none by default.
    ///   - summary: What the actions are about, such as a price, at the bar's leading edge.
    public init(
        isLoading: Bool = false,
        primary: BarAction,
        secondary: BarAction? = nil,
        @ViewBuilder summary: () -> Summary
    ) {
        self.init(
            isLoading: isLoading,
            primary: primary,
            secondary: secondary,
            summaryAccessibility: ActionBarLook.summaryAccessibility,
            summary: summary
        )
    }

    /// Creates an action bar whose summary VoiceOver hears as `summaryAccessibility` says: for a kit bar whose summary
    /// holds controls of its own, such as a toggle, which must stay elements of their own.
    init(
        isLoading: Bool,
        primary: BarAction,
        secondary: BarAction?,
        summaryAccessibility: ViewAccessibility,
        @ViewBuilder summary: () -> Summary
    ) {
        self.isLoading = isLoading
        self.primary = primary
        self.secondary = secondary
        self.summaryAccessibility = summaryAccessibility
        self.summary = summary()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The bar.
    public var body: some View {
        let metrics = ActionBarMetrics(theme.components.actionBar, in: theme)
        let hasSummary = Summary.self != EmptyView.self
        let layout = theme.sideBySideLayout(
            alignment: .center,
            spacing: metrics.spacing,
            stackedSpacing: metrics.spacing
        )
        layout {
            if hasSummary {
                summary
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .viewAccessibility(summaryAccessibility)
            }
            HStack(spacing: metrics.spacing) {
                if let secondary {
                    ActionBarButton(action: secondary, kind: .secondary, isLoading: false, fills: !hasSummary)
                        .modifier(ActionBarDisabling(action: secondary, kind: .secondary))
                }
                ActionBarButton(action: primary, kind: .primary, isLoading: isLoading, fills: !hasSummary)
                    .modifier(ActionBarDisabling(action: primary, kind: .primary))
            }
        }
        .modifier(ActionBarReasons(secondary: secondary?.disabledReason, primary: primary.disabledReason))
        .padding(.vertical, metrics.padding.vertical)
        .padding(.horizontal, metrics.padding.horizontal)
        .frame(maxWidth: .infinity)
        .surface(.bar, extendingInto: .bottom)
        .viewAccessibility(ActionBarLook.accessibility)
        .onChange(of: isLoading) { _, isLoading in
            ActionBarLook.loadingChanged(
                isLoading,
                events: ActionBarEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
    }
}

extension ActionBar where Summary == EmptyView {
    /// Creates an action bar without a summary, whose buttons share its width.
    ///
    /// - Parameters:
    ///   - isLoading: Whether the app is working on the primary action: its button shows a spinner and waits.
    ///   - primary: The main action.
    ///   - secondary: Another action, before the main one; none by default.
    public init(isLoading: Bool = false, primary: BarAction, secondary: BarAction? = nil) {
        self.init(isLoading: isLoading, primary: primary, secondary: secondary) { EmptyView() }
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
        let button = Button(role: action.role) {
            ActionBarLook.tap(action, kind: kind, events: ActionBarEvents(log: log))
        } label: {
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
        .viewAccessibility(ActionBarLook.buttonAccessibility(isLoading: isLoading))
        switch kind {
        case .primary: button.buttonStyle(.primary)
        case .secondary: button.buttonStyle(.secondary)
        }
    }
}

/// What VoiceOver hears of an action bar, and what its taps and loading do.
enum ActionBarLook {
    /// What VoiceOver hears of the bar: a group whose summary and buttons keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// What VoiceOver hears of the summary: one element, read before the actions.
    static let summaryAccessibility = ViewAccessibility(element: .combined, sortPriority: 1)

    /// What VoiceOver hears of a button: its title, as the system reads a button, with "In progress" as its value
    /// while it loads.
    static func buttonAccessibility(isLoading: Bool) -> ViewAccessibility {
        ViewAccessibility(value: isLoading ? InProgressAnnouncement.value : nil)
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

/// What an action bar writes to the log, under "ui.action-bar": taps on its actions, its loading, and the actions it
/// shows disabled.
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
}

/// An action bar's padding and spacing where it's drawn: its tokens over the theme's, at the density there.
struct ActionBarMetrics: Hashable {
    /// The space inside the bar.
    let padding: Theme.ControlPadding
    /// The space between its summary and actions.
    let spacing: CGFloat

    /// The metrics of an action bar with `tokens` in `theme`.
    init(_ tokens: ActionBarTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.padding(
            tokens.padding?.scaled(by: theme.density.scale)
                ?? Theme.ControlPadding(vertical: theme.spacing.medium, horizontal: theme.spacing.large)
        )
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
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
