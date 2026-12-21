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
/// disables both.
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
/// its value while it loads; Voice Control answers to each button's title, and each shows the theme's focus ring
/// under a keyboard. The space inside it and between its parts come from ``ActionBarTokens``.
///
/// It writes to the log under "ui.action-bar": at info each tap on its primary or secondary action, and at debug each
/// time it starts or stops loading. Never its words or the summary's.
///
/// Don't put more than two actions in it: more choices belong in the screen. Don't use it for navigation between
/// sections: that's a tab bar.
///
/// - Made of: the theme's bar surface, the caller's summary, and buttons in the ``PrimaryButtonStyle`` and
///   ``SecondaryButtonStyle`` with a `ProgressView`.
/// - Used by: ``FilterSheet``, ``PermissionPrompt`` and ``ReportForm`` (each with its one action), ``PreferenceForm``,
///   ``BidPanel``, with the auction's standing as its summary,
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
                }
                ActionBarButton(action: primary, kind: .primary, isLoading: isLoading, fills: !hasSummary)
            }
        }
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

/// An action a bar offers: its title, an optional symbol, its role, whether it can be taken now, and what it does.
///
/// ```swift
/// BarAction("Buy now") { buy() }
/// BarAction("Add to cart", systemImage: "cart.badge.plus") { add() }
/// BarAction("Decline", role: .destructive) { decline() }
/// BarAction("Place order", isEnabled: cart.address != nil) { placeOrder() }
/// ```
public struct BarAction {
    let title: Text
    let systemImage: String?
    let role: ButtonRole?
    let isEnabled: Bool
    let perform: () -> Void

    /// Creates an action titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the action does, such as "Buy now".
    ///   - systemImage: An SF Symbol before the title; none by default.
    ///   - role: The action's role, such as destructive; none by default.
    ///   - isEnabled: Whether it can be taken now: disabled, its button is dimmed and takes no taps, while the bar's
    ///     other action stays live; enabled by default.
    ///   - action: What it does.
    public init(
        _ titleKey: LocalizedStringKey,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(title: Text(titleKey), systemImage: systemImage, role: role, isEnabled: isEnabled, perform: action)
    }

    /// Creates an action titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleResource),
            systemImage: systemImage,
            role: role,
            isEnabled: isEnabled,
            perform: action
        )
    }

    /// Creates an action titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(title: Text(title), systemImage: systemImage, role: role, isEnabled: isEnabled, perform: action)
    }

    /// Creates an action titled by a `Text` you have formatted or styled.
    public init(
        _ title: Text,
        systemImage: String? = nil,
        role: ButtonRole? = nil,
        isEnabled: Bool = true,
        action: @escaping () -> Void
    ) {
        self.init(title: title, systemImage: systemImage, role: role, isEnabled: isEnabled, perform: action)
    }

    private init(
        title: Text,
        systemImage: String?,
        role: ButtonRole?,
        isEnabled: Bool,
        perform: @escaping () -> Void
    ) {
        self.title = title
        self.systemImage = systemImage
        self.role = role
        self.isEnabled = isEnabled
        self.perform = perform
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

/// What an action bar writes to the log, under "ui.action-bar": taps on its actions, and its loading.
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
