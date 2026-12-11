import Accessibility
import NamusKitCore
import SwiftUI

/// Content shown only once the person may see it, with the real reason it's hidden and one way forward: "Upgrade to
/// see who liked you", "Contact details show once she accepts", "Request photo access".
///
/// ```swift
/// GatedContent(
///     state: photos.access,
///     reason: .request,
///     message: Text("Asha shares her photos on request"),
///     actionTitle: Text("Request photos")
/// ) {
///     requestPhotos()
/// } content: {
///     PhotoGrid(photos.placeholders)
/// }
/// ```
///
/// While it's ``GateState/locked``, the content is blurred past recognition under a lock and the app's message, which
/// says why it's hidden, and the action follows it as a ``SecondaryButtonStyle`` button. Once the action is taken and
/// waits on someone else, ``GateState/requested``, the button says "Requested" and takes no taps. ``GateState/unlocked``
/// shows the content as it is, with no button. Content and button sit on the theme's ``SurfaceRole/card``, with the
/// space from the ``GatedContentTokens``.
///
/// The message is the real reason, and the action the real way forward: the ``GateReason`` says which, and the log
/// writes it. Keep what the person may not see off the device until they may, as `concealed(_:label:)` says: this only
/// hides what's on the screen.
///
/// VoiceOver reads the message in place of the hidden content, never the content, then the button by its words, which
/// Voice Control answers to; the button takes taps over at least ``HitArea/minimumSize`` and shows the theme's focus
/// ring. When the state changes while it shows, VoiceOver hears "Locked", "Requested" or "Unlocked".
///
/// It writes to the log under "ui.gated-content": at notice as it appears, as its state or reason changes and as it
/// goes, with both; at info each tap on its action, with the reason; and at debug as it announces a change. The
/// concealment writes under "ui.concealed" as the content is hidden or shown. Never the message or the content.
///
/// Don't use it to hurry anyone or to hide a price: the message says what's true, and the action does what it says.
///
/// - Made of: `concealed(_:label:)` over the app's content, and a button in ``SecondaryButtonStyle``, on the theme's
///   card surface.
/// - Used by: an app's profiles, contact details, likes and photos shown only once allowed.
public struct GatedContent<Content: View>: View {
    private let state: GateState
    private let reason: GateReason
    private let message: Text
    private let actionTitle: Text?
    private let action: (() -> Void)?
    private let content: Content

    /// Creates content held back until the person may see it.
    ///
    /// - Parameters:
    ///   - state: Whether the content is hidden, asked for or shown.
    ///   - reason: Why it's hidden.
    ///   - message: The real reason, in a few words, shown over the hidden content and read in its place.
    ///   - actionTitle: The way forward, such as "Request photos"; with `action`, the content has a button while it's
    ///     hidden.
    ///   - action: What the button does.
    ///   - content: The content, or a placeholder of it while the person may not see it.
    public init(
        state: GateState,
        reason: GateReason,
        message: Text,
        actionTitle: Text? = nil,
        action: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.state = state
        self.reason = reason
        self.message = message
        self.actionTitle = actionTitle
        self.action = action
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log

    /// The content, hidden or shown, and its way forward.
    public var body: some View {
        let tokens = theme.components.gatedContent
        let padding = tokens.padding(in: theme)
        VStack(spacing: tokens.spacing(in: theme)) {
            content
                .concealed(state != .unlocked, label: message)
            if let button = GatedContentLook.button(state: state, hasAction: actionTitle != nil && action != nil) {
                Button {
                    if let action {
                        GatedContentLook.tap(action, reason: reason, events: GatedContentEvents(log: log))
                    }
                } label: {
                    switch button {
                    case .action: actionTitle
                    case .requested: Text(GatedContentLook.requested)
                    }
                }
                .buttonStyle(.secondary)
                .disabled(button == .requested)
            }
        }
        .padding(.vertical, padding.vertical)
        .padding(.horizontal, padding.horizontal)
        .surface(.card)
        .viewAccessibility(GatedContentLook.accessibility)
        .logsShowing(GatedContentSummary(state: state, reason: reason), as: GatedContentEvents.self)
        .onChange(of: state) { _, state in
            GatedContentLook.stateChanged(to: state, events: GatedContentEvents(log: log), locale: locale)
        }
    }
}

/// What the log may say about gated content: its state and why it's hidden, never the message or the content.
struct GatedContentSummary: Equatable {
    /// Whether the content is hidden, asked for or shown.
    let state: GateState
    /// Why it's hidden.
    let reason: GateReason
}

/// What gated content's button says, what VoiceOver hears of it, and what its taps and changes do.
enum GatedContentLook {
    /// The button under hidden content.
    enum ButtonKind: Equatable {
        /// The app's way forward.
        case action
        /// "Requested", taking no taps: the way forward was taken and waits on someone else.
        case requested
    }

    /// What VoiceOver hears of gated content: a group whose message and button keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)

    /// The button gated content in `state` shows, given whether the app gave an action (`hasAction`): the action while
    /// it's locked, "Requested" while it's asked for, and none once it's shown or where there's no way forward.
    static func button(state: GateState, hasAction: Bool) -> ButtonKind? {
        switch state {
        case .locked: hasAction ? .action : nil
        case .requested: .requested
        case .unlocked: nil
        }
    }

    /// "Requested": the button's words once the way forward was taken.
    static var requested: LocalizedStringResource {
        LocalizedStringResource(
            "gated-content.requested",
            defaultValue: "Requested",
            bundle: #bundle,
            comment: """
                A dimmed button under hidden photos or details, once the person asked to see them and waits for an \
                answer.
                """
        )
    }

    /// What VoiceOver hears when hidden content's state changes to `state`: "Locked", "Requested" or "Unlocked".
    static func announcement(for state: GateState) -> LocalizedStringResource {
        switch state {
        case .locked:
            LocalizedStringResource(
                "gated-content.locked",
                defaultValue: "Locked",
                bundle: #bundle,
                comment: "What VoiceOver says when photos or details are hidden again until the person may see them."
            )
        case .requested:
            requested
        case .unlocked:
            LocalizedStringResource(
                "gated-content.unlocked",
                defaultValue: "Unlocked",
                bundle: #bundle,
                comment: "What VoiceOver says when hidden photos or details become visible, such as after an accepted request."
            )
        }
    }

    /// What a tap on the action does: writes it, with `reason`, to `events`, then runs `action`.
    static func tap(_ action: () -> Void, reason: GateReason, events: GatedContentEvents) {
        events.actionTapped(reason: reason)
        action()
    }

    /// The state changed to `state` while the content showed: announced in `locale`, and written to `events`.
    static func stateChanged(
        to state: GateState,
        events: GatedContentEvents,
        locale: Locale,
        announce: (String) -> Void = { AccessibilityNotification.Announcement($0).post() }
    ) {
        var words = announcement(for: state)
        words.locale = locale
        events.announced(state)
        announce(String(localized: words))
    }
}

/// What gated content writes to the log, under "ui.gated-content": when it shows, changes and goes, with its state and
/// reason; a tap on its action; and the change it announces.
struct GatedContentEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.gated-content"

    /// Events written to `log`, under gated content's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The content appeared.
    func appeared(_ summary: GatedContentSummary) {
        log.notice("appeared state=\(name: summary.state) reason=\(name: summary.reason)")
    }

    /// Its state or reason changed while it showed.
    func changed(_ summary: GatedContentSummary) {
        log.notice("changed state=\(name: summary.state) reason=\(name: summary.reason)")
    }

    /// The content went.
    func disappeared() {
        log.notice("disappeared")
    }

    /// A person tapped the way forward for content hidden for `reason`.
    func actionTapped(reason: GateReason) {
        log.info("actionTapped reason=\(name: reason)")
    }

    /// The content announced its change to `state`.
    func announced(_ state: GateState) {
        log.debug("announced state=\(name: state)")
    }
}

#Preview("Gated content") {
    ThemesPreview {
        VStack {
            GatedContent(
                state: .locked,
                reason: .acceptance,
                message: Text(verbatim: "Contact details show once she accepts"),
                actionTitle: Text(verbatim: "Send request")
            ) {} content: {
                Text(verbatim: "+91 98765 43210")
            }
            GatedContent(
                state: .requested,
                reason: .request,
                message: Text(verbatim: "Photos show once Asha accepts")
            ) {
                Text(verbatim: "Photos")
            }
            GatedContent(state: .unlocked, reason: .plan, message: Text(verbatim: "Upgrade to see")) {
                Text(verbatim: "12 people liked you")
            }
        }
        .frame(width: 300)
    }
}
