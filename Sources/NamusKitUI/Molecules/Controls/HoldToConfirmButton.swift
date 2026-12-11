import NamusKitCore
import SwiftUI

/// A button that acts only once it's held, for an action that's hard to undo: send an SOS, delete everything, end a
/// call for everyone.
///
/// People press and hold it for `duration`: a ring at its leading edge fills at an even pace as they hold, and the
/// action runs when it's full, with the theme's impact haptic. Let go early and the ring empties, and nothing happens.
/// Everyone who doesn't hold, because they use VoiceOver, Voice Control, a keyboard or Switch Control, activates it as
/// any button, and it asks first, in the app's words, `confirmationTitle`, with the button's title as the action and a
/// "Cancel": that question is the deliberate step that holding is for touch. The button is drawn on its tone's quiet
/// surface, in the theme's button shape, with the theme's edge and focus ring; disabled, as `.disabled(true)` makes it,
/// it's neutral and neither holds nor asks. Its size, a symbol inside the ring and the spacing come from
/// ``HoldToConfirmButtonTokens``.
///
/// ```swift
/// HoldToConfirmButton(
///     "Send SOS",
///     duration: .seconds(2),
///     tone: .danger,
///     confirmationTitle: Text("Send an SOS to your emergency contacts?")
/// ) {
///     safety.sendAlert()
/// }
/// ```
///
/// VoiceOver reads it as a button named by its title, with the hint "Asks you to confirm"; it never names the gesture,
/// so the title says what it does, "Send SOS", never "Hold to send". Voice Control answers to the title.
///
/// It writes to the log under "ui.hold-to-confirm-button": at debug when a hold begins, and when one is let go early,
/// with how far it got in quarters; at info when the action runs, with whether a hold or the confirmation asked for it.
/// Never its title.
///
/// Don't use it for everyday actions, which should take a tap, or to slow people down where nothing is at stake. Don't
/// put a second question after it in the app: it has already asked.
///
/// - Made of: `holdAction(duration:progress:label:perform:)`, a progress view with ``RingProgressViewStyle``, an
///   ``Icon`` of the tokens' symbol inside the ring where they give one, the title in a text role, and the kit's button
///   colours, edge and focus ring; and the system's confirmation dialog.
/// - Used by: an app's SOS, account deletion and other actions that are hard to undo.
public struct HoldToConfirmButton: View {
    private let title: Text
    private let duration: Duration
    private let tone: Tone
    private let confirmationTitle: Text
    private let action: () -> Void

    /// Creates a hold-to-confirm button titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the button does, such as "Send SOS".
    ///   - duration: How long people hold before it acts; two seconds by default.
    ///   - tone: The tone it's drawn in: the accent by default, danger for an alert or a deletion.
    ///   - confirmationTitle: The question asked of everyone who activates it rather than holding it, such as "Send an
    ///     SOS to your emergency contacts?".
    ///   - action: What it does once held, or confirmed.
    public init(
        _ titleKey: LocalizedStringKey,
        duration: Duration = .seconds(2),
        tone: Tone = .accent,
        confirmationTitle: Text,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleKey),
            duration: duration,
            tone: tone,
            confirmationTitle: confirmationTitle,
            action: action
        )
    }

    /// Creates a hold-to-confirm button titled by a localized string resource, such as one from a package's own
    /// bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        duration: Duration = .seconds(2),
        tone: Tone = .accent,
        confirmationTitle: Text,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(titleResource),
            duration: duration,
            tone: tone,
            confirmationTitle: confirmationTitle,
            action: action
        )
    }

    /// Creates a hold-to-confirm button titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        duration: Duration = .seconds(2),
        tone: Tone = .accent,
        confirmationTitle: Text,
        action: @escaping () -> Void
    ) {
        self.init(
            title: Text(title),
            duration: duration,
            tone: tone,
            confirmationTitle: confirmationTitle,
            action: action
        )
    }

    /// Creates a hold-to-confirm button titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the button does.
    ///   - duration: How long people hold before it acts.
    ///   - tone: The tone it's drawn in.
    ///   - confirmationTitle: The question asked of everyone who activates it rather than holding it.
    ///   - action: What it does once held, or confirmed.
    public init(
        _ title: Text,
        duration: Duration = .seconds(2),
        tone: Tone = .accent,
        confirmationTitle: Text,
        action: @escaping () -> Void
    ) {
        self.init(title: title, duration: duration, tone: tone, confirmationTitle: confirmationTitle, action: action)
    }

    private init(title: Text, duration: Duration, tone: Tone, confirmationTitle: Text, action: @escaping () -> Void) {
        self.title = title
        self.duration = duration
        self.tone = tone
        self.confirmationTitle = confirmationTitle
        self.action = action
    }

    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    /// How far the hold has gone, from 0 to 1, which the ring shows.
    @State private var held = 0.0
    /// Whether the question is showing.
    @State private var isAsking = false

    /// The button.
    public var body: some View {
        let accessibility = HoldToConfirmLook.accessibility(title: title, isEnabled: isEnabled)
        HoldToConfirmButtonFace(title: title, tone: tone, held: held, isFocused: isFocused)
        .holdAction(
            duration: duration,
            progress: $held,
            label: title,
            accessibility: .ownedByControl,
            report: { HoldToConfirmLook.report($0, events: HoldToConfirmButtonEvents(log: log)) },
            perform: { _ in
                HoldToConfirmLook.confirm(source: .hold, events: HoldToConfirmButtonEvents(log: log), action: action)
            }
        )
        .focusable(isEnabled)
        .focused($isFocused)
        .onKeyPress(keys: HoldToConfirmLook.askingKeys) { press in
            HoldToConfirmLook.keyPress(press.key, isEnabled: isEnabled, ask: ask)
        }
        .viewAccessibility(accessibility) { (_: HoldToConfirmLook.Ask) in
            ask()
        }
        .confirmationDialog(confirmationTitle, isPresented: $isAsking, titleVisibility: .visible) {
            Button(role: tone == .danger ? .destructive : nil) {
                HoldToConfirmLook.confirm(
                    source: .accessibility,
                    events: HoldToConfirmButtonEvents(log: log),
                    action: action
                )
            } label: {
                title
            }
            Button(role: .cancel) {} label: {
                Text(KitWords.cancel)
            }
        }
    }

    /// Asks before acting, for everyone who activates the button rather than holding it. Disabled, nothing asks: the
    /// button offers VoiceOver no activation, and ``HoldToConfirmLook/keyPress(_:isEnabled:ask:)`` no key.
    private func ask() {
        isAsking = true
    }
}

/// What a hold-to-confirm button draws: the ring that fills as it's held, at its leading edge, and its title, on its
/// tone's quiet surface in the theme's button shape, with the theme's edge, and the theme's focus ring while it has the
/// keyboard's focus. Disabled, it's neutral.
struct HoldToConfirmButtonFace: View {
    /// What the button does.
    let title: Text
    /// The tone it's drawn in.
    let tone: Tone
    /// How far a hold has gone, from 0 to 1.
    let held: Double
    /// Whether the button has the keyboard's focus.
    let isFocused: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @TextScale(relativeTo: .caption) private var ringTextScale

    var body: some View {
        let tokens = theme.components.holdToConfirmButton
        let metrics = ButtonMetrics(tokens.controlSize ?? .large, sizes: theme.sizes)
        let shape = theme.corners.button
        let colors = ButtonColors.colors(.tinted, tone: tone, isEnabled: isEnabled, in: theme.palette)
        let ringSide = RingMetrics.side(HoldToConfirmLook.ringSize, sizes: theme.sizes, textScale: ringTextScale)
        HStack(spacing: TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)) {
            ZStack {
                ProgressView(value: held)
                    .progressViewStyle(.ring(tone: tone))
                    .controlSize(HoldToConfirmLook.ringSize)
                if let symbol = tokens.symbol {
                    Icon(systemImage: symbol, coloring: .inherited, textStyle: .caption)
                }
            }
            // The ring sits on the title's line and reaches into the padding above and below it, so the button is as
            // tall as the kit's other buttons of its size, whose height is the title's line and the padding.
            .frame(width: ringSide, height: 0)
            title
                .textLook(.controlLabel(metrics.textStyle))
                .multilineTextAlignment(.leading)
                .fixedSize(horizontal: false, vertical: true)
        }
        .foregroundStyle(colors.label)
        .padding(.vertical, metrics.padding.vertical)
        .padding(.horizontal, metrics.horizontalPadding(in: shape))
        .background(colors.fill ?? .clear, in: shape)
        .controlEdge(in: shape)
        .contentShape(shape)
        .focusRing(isFocused: isFocused, in: shape)
        .pressResponse(isPressed: held > 0, settles: false)
    }
}

/// What a hold-to-confirm button says, what it writes of a hold, and what confirming does.
enum HoldToConfirmLook {
    /// The size of the ring at the button's leading edge: the smallest, which sits on the title's line.
    static let ringSize = ControlSize.mini
    /// The keys that activate the button from the keyboard, as they activate any button: Return and Space.
    static let askingKeys: Set<KeyEquivalent> = [.return, .space]

    /// What pressing `key` does: while the button is enabled, Return or Space asks, through `ask`, and is handled;
    /// disabled, or for any other key, nothing asks, and the press is left to the views around the button.
    static func keyPress(_ key: KeyEquivalent, isEnabled: Bool, ask: () -> Void) -> KeyPress.Result {
        guard isEnabled, askingKeys.contains(key) else { return .ignored }
        ask()
        return .handled
    }

    /// The one action activating the button runs: ask first.
    enum Ask: Hashable, Sendable {
        /// Show the question.
        case ask
    }

    /// Where a confirmation came from.
    enum Source: Hashable, Sendable, CaseIterable {
        /// A completed hold.
        case hold
        /// The question, answered by everyone who activated the button rather than holding it.
        case accessibility
    }

    /// Writes that the action runs, and from where, to `events`, then runs `action`.
    static func confirm(source: Source, events: HoldToConfirmButtonEvents, action: () -> Void) {
        events.confirmed(source: source)
        action()
    }

    /// Writes what the hold told, `report`, to `events`: a hold beginning, or one let go early, with how far it got in
    /// quarters. A hold that ran its time tells neither, whichever order SwiftUI reports its release and completion.
    static func report(_ report: HoldReport, events: HoldToConfirmButtonEvents) {
        switch report {
        case .began:
            events.holdBegan()
        case .letGo(let progress):
            events.holdCancelled(band: band(of: progress))
        }
    }

    /// How far a hold got, in quarters: 0 for less than a quarter, up to 3 for three quarters or more.
    static func band(of progress: Double) -> Int {
        guard progress.isFinite else { return 0 }
        return min(max(Int(progress * 4), 0), 3)
    }

    /// What VoiceOver hears of the button: its title, as a button, which asks before it acts when activated, as the
    /// hint says; Voice Control answers to the title. Disabled, it neither asks nor hints. It takes presses over at
    /// least the minimum area.
    static func accessibility(title: Text, isEnabled: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(title)),
            hint: isEnabled ? .kit(asksToConfirmWords) : nil,
            traits: .isButton,
            activation: isEnabled ? ViewAccessibility.ActionValue(Ask.ask) : nil,
            inputLabels: [.given(title)],
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// "Asks you to confirm": VoiceOver's hint on the button.
    static var asksToConfirmWords: LocalizedStringResource {
        LocalizedStringResource(
            "Asks you to confirm",
            bundle: #bundle,
            comment: """
                VoiceOver's hint on a button that acts only when held down, such as one that sends an SOS: activating \
                it with VoiceOver shows a question to confirm first, instead of holding.
                """
        )
    }
}

/// What a hold-to-confirm button writes to the log, under "ui.hold-to-confirm-button": a hold beginning, a hold let
/// go early with how far it got, and the action running, with where from. Never its title.
struct HoldToConfirmButtonEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.hold-to-confirm-button"

    /// Events written to `log`, under the button's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A hold began.
    func holdBegan() {
        log.debug("holdBegan")
    }

    /// A hold was let go early, `band` quarters of the way.
    func holdCancelled(band: Int) {
        log.debug("holdCancelled band=\(band)")
    }

    /// The action runs, asked for from `source`.
    func confirmed(source: HoldToConfirmLook.Source) {
        log.info("confirmed source=\(name: source)")
    }
}

#Preview("Hold to confirm button") {
    ThemesPreview {
        HoldToConfirmButton(
            String("Send SOS"),
            tone: .danger,
            confirmationTitle: Text(verbatim: "Send an SOS to your emergency contacts?")
        ) {}
            .componentTokens(\.holdToConfirmButton, HoldToConfirmButtonTokens(symbol: "sos"))
        HoldToConfirmButton(
            String("Delete everything"),
            duration: .seconds(3),
            tone: .danger,
            confirmationTitle: Text(verbatim: "Delete all your data?")
        ) {}
        HoldToConfirmButton(String("Send SOS"), confirmationTitle: Text(verbatim: "Send?")) {}
            .disabled(true)
    }
}
