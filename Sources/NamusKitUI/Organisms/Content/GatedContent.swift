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
/// While it's ``GateState/locked``, the content is blurred past recognition, and under it a lock and the app's message
/// say why it's hidden, whatever the content's height, even a single line; the action follows as a
/// ``SecondaryButtonStyle`` button. Once the action is taken and waits on someone else, ``GateState/requested``, the
/// lock and message stay and the button says "Requested" and takes no taps. ``GateState/unlocked`` shows the content
/// as it is, with no message or button. Content, message and button sit on the theme's ``SurfaceRole/card``, with the
/// message's role and the space from the ``GatedContentTokens``.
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
/// goes, with both; and at info each tap on its action, with the reason. The concealment writes under "ui.concealed"
/// as the content is hidden or shown. Never the message or the content.
///
/// Don't use it to hurry anyone or to hide a price: the message says what's true, and the action does what it says.
///
/// - Made of: the concealment of `concealed(_:label:)` over the app's content, an ``Icon`` of a lock and the message in
///   a text role, and a button in ``SecondaryButtonStyle``, on the theme's card surface.
/// - Used by: ``ProfilePhotoGallery``'s concealed photos, ``ProfileTile`` while it's hidden, and an app's profiles,
///   contact details, likes and photos shown only once allowed.
public struct GatedContent<Content: View>: View {
    private let state: GateState
    private let reason: GateReason
    private let message: Text
    private let wayForward: (title: Text, action: () -> Void)?
    private let content: Content

    /// Creates content held back until the person may see it, with a way forward: a button while it's hidden.
    ///
    /// - Parameters:
    ///   - state: Whether the content is hidden, asked for or shown.
    ///   - reason: Why it's hidden.
    ///   - message: The real reason, in a few words, shown under the hidden content and read in its place.
    ///   - actionTitle: The way forward, such as "Request photos".
    ///   - action: What the button does.
    ///   - content: The content, or a placeholder of it while the person may not see it.
    public init(
        state: GateState,
        reason: GateReason,
        message: Text,
        actionTitle: Text,
        action: @escaping () -> Void,
        @ViewBuilder content: () -> Content
    ) {
        self.init(state: state, reason: reason, message: message, wayForward: (actionTitle, action), content: content)
    }

    /// Creates content held back until the person may see it, with no way forward the person can take, such as
    /// details shown once someone else accepts.
    ///
    /// - Parameters:
    ///   - state: Whether the content is hidden, asked for or shown.
    ///   - reason: Why it's hidden.
    ///   - message: The real reason, in a few words, shown under the hidden content and read in its place.
    ///   - content: The content, or a placeholder of it while the person may not see it.
    public init(state: GateState, reason: GateReason, message: Text, @ViewBuilder content: () -> Content) {
        self.init(state: state, reason: reason, message: message, wayForward: nil, content: content)
    }

    /// Creates content held back until the person may see it, with the way forward an app gave a kit view that holds
    /// it, such as a profile's tile: a button where the app gave both its words and its action, and none where it left
    /// either out.
    init(
        state: GateState,
        reason: GateReason,
        message: Text,
        actionTitle: Text?,
        action: (() -> Void)?,
        @ViewBuilder content: () -> Content
    ) {
        let wayForward = actionTitle.flatMap { title in action.map { (title: title, action: $0) } }
        self.init(state: state, reason: reason, message: message, wayForward: wayForward, content: content)
    }

    private init(
        state: GateState,
        reason: GateReason,
        message: Text,
        wayForward: (title: Text, action: () -> Void)?,
        @ViewBuilder content: () -> Content
    ) {
        self.state = state
        self.reason = reason
        self.message = message
        self.wayForward = wayForward
        self.content = content()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    /// The content, hidden or shown, and its way forward.
    public var body: some View {
        let tokens = theme.components.gatedContent
        let padding = tokens.padding(in: theme)
        let isHidden = GatedContentLook.isHidden(state)
        VStack(spacing: tokens.spacing(in: theme)) {
            content
                .concealed(isHidden)
                .anchorPreference(key: GatedContentBounds.self, value: .bounds) { $0 }
            if isHidden {
                GatedContentMessage(message: message, role: tokens.resolvedMessageTextRole)
            }
            if let button = GatedContentLook.button(state: state, hasAction: wayForward != nil) {
                Button {
                    if let wayForward {
                        GatedContentLook.tap(wayForward.action, reason: reason, events: GatedContentEvents(log: log))
                    }
                } label: {
                    switch button {
                    case .action: wayForward?.title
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
            GatedContentLook.stateChanged(to: state, locale: locale, announcer: announcer)
        }
    }
}

/// The lock and the message saying why the content is hidden, under it: one element, which VoiceOver reads in the
/// hidden content's place.
private struct GatedContentMessage: View {
    let message: Text
    let role: TextRole

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
            Icon(systemImage: ConcealedLook.symbol, coloring: .inherited)
                .viewAccessibility(.hidden)
            message
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .textRole(role)
        .textMarkRoom()
        .viewAccessibility(GatedContentLook.messageAccessibility(message))
    }
}

/// Where gated content's own content sits, hidden or shown, for a kit view that lays something over it alone, such as
/// a profile's gallery, whose halves page over a hidden photo: the content takes no taps while it's hidden, and the
/// message and the button under it keep theirs. Nil where there's no gated content.
struct GatedContentBounds: PreferenceKey {
    static var defaultValue: Anchor<CGRect>? {
        nil
    }

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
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

    /// Whether the content is hidden in `state`, under its lock and message: while it's locked or asked for.
    static func isHidden(_ state: GateState) -> Bool {
        state != .unlocked
    }

    /// What VoiceOver hears of the lock and the message: one element, the message, in the hidden content's place.
    static func messageAccessibility(_ message: Text) -> ViewAccessibility {
        .reading(.given(message))
    }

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
                comment: """
                    What VoiceOver says when hidden photos or details become \
                    visible, such as after an accepted request.
                    """
            )
        }
    }

    /// What a tap on the action does: writes it, with `reason`, to `events`, then runs `action`.
    static func tap(_ action: () -> Void, reason: GateReason, events: GatedContentEvents) {
        events.actionTapped(reason: reason)
        action()
    }

    /// The state changed to `state` while the content showed: announced in `locale` through `announcer`. The log has
    /// it from the change of what the content shows.
    @MainActor
    static func stateChanged(to state: GateState, locale: Locale, announcer: Announcer) {
        var words = announcement(for: state)
        words.locale = locale
        announcer.announce(String(localized: words))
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
