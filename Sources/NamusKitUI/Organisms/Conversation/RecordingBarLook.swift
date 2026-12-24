import NamusKitCore
import SwiftUI

/// A button a ``RecordingBar`` offers.
enum RecordingBarButton: Hashable, Sendable, CaseIterable {
    /// Throws the recording away.
    case delete
    /// Puts the recording on hold.
    case pause
    /// Goes on recording after a hold.
    case resume
    /// Sends the recording.
    case send

    /// Its name, for VoiceOver, Voice Control and tooltips: what it does to the recording.
    var title: LocalizedStringResource {
        switch self {
        case .delete:
            LocalizedStringResource(
                "Delete Recording",
                bundle: #bundle,
                comment: "The button beside a voice message being recorded that throws the recording away."
            )
        case .pause:
            LocalizedStringResource(
                "Pause Recording",
                bundle: #bundle,
                comment: "The button beside a voice message being recorded that puts the recording on hold."
            )
        case .resume:
            LocalizedStringResource(
                "Resume Recording",
                bundle: #bundle,
                comment: "The button beside a voice message on hold that goes on recording it."
            )
        case .send:
            KitWords.send
        }
    }

    /// Its symbol.
    var systemImage: String {
        switch self {
        case .delete: "trash"
        case .pause: "pause.fill"
        case .resume: "mic.fill"
        case .send: "paperplane.fill"
        }
    }

    /// How it's drawn: Send on the accent's fill, as the composer's main button is, the others as symbols alone.
    var style: IconButton.Style {
        self == .send ? .primary : .borderless
    }

    /// Its name in the log.
    var logName: String {
        switch self {
        case .delete: "deleteTapped"
        case .pause: "pauseTapped"
        case .resume: "resumeTapped"
        case .send: "sendTapped"
        }
    }
}

/// The app's actions a recording bar's buttons run; a nil action has no button.
struct RecordingBarActions {
    /// Throws the recording away.
    let onDelete: () -> Void
    /// Puts the recording on hold.
    let onPause: (() -> Void)?
    /// Goes on recording after a hold.
    let onResume: (() -> Void)?
    /// Sends the recording.
    let onSend: (() -> Void)?
}

/// What a recording bar shows and says, which buttons it offers, and what they do: pure value code, and the seam its
/// buttons call.
enum RecordingBarLook {
    /// What VoiceOver hears of the hint to slide away: nothing, as it names a gesture; the send button's own actions
    /// send and cancel.
    static let hintAccessibility = ViewAccessibility.hidden

    /// "Slide to cancel".
    static var slideToCancel: LocalizedStringResource {
        LocalizedStringResource(
            "Slide to cancel",
            bundle: #bundle,
            comment: """
                The hint beside a voice message being recorded while a finger holds the record button: moving the \
                finger away throws the recording away. VoiceOver doesn't read it.
                """
        )
    }

    /// What VoiceOver calls the status: "Recording" while it records, "Recording paused" on hold.
    static func statusWords(_ phase: RecordingPhase) -> LocalizedStringResource {
        switch phase {
        case .held, .locked:
            SendButtonLook.recording
        case .paused:
            pausedWords
        }
    }

    /// "Recording paused": what VoiceOver calls a recording on hold.
    static var pausedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Recording paused",
            bundle: #bundle,
            comment: "What VoiceOver calls a voice message on hold while it's recorded, before its length."
        )
    }

    /// What VoiceOver hears of the ring beside the app's player while the recording is on hold: one element, "Recording
    /// paused", with no time, since the player reads the length.
    static let pausedAccessibility = ViewAccessibility(element: .ignoringParts, label: .words(.kit(pausedWords)))

    /// What the time shows: the time running since the recording began, or the length recorded while it's on hold.
    static func time(of phase: RecordingPhase) -> DurationContent {
        switch phase {
        case .held(let since), .locked(let since): .running(since: since, pausedAt: nil)
        case .paused(let length): .length(length)
        }
    }

    /// What VoiceOver hears of the status at `now`: the phase's words with the time as their value, read on focus.
    static func statusAccessibility(_ phase: RecordingPhase, now: Date) -> ViewAccessibility {
        DurationFormat.accessibility(time(of: phase), now: now, name: statusWords(phase))
    }

    /// Whether the recording runs, which a filled dot shows; a ring shows it on hold.
    static func isRecording(_ phase: RecordingPhase) -> Bool {
        if case .paused = phase { false } else { true }
    }

    /// The buttons `phase` offers, in the order they're drawn: none while a finger holds it; then Delete, Pause or
    /// Resume where the app can, and Send where the app sends from the bar.
    static func buttons(
        for phase: RecordingPhase,
        canPause: Bool,
        canResume: Bool,
        canSend: Bool
    ) -> [RecordingBarButton] {
        let middle: RecordingBarButton?
        switch phase {
        case .held: return []
        case .locked: middle = canPause ? .pause : nil
        case .paused: middle = canResume ? .resume : nil
        }
        return [.delete] + [middle].compactMap(\.self) + (canSend ? [.send] : [])
    }

    /// Where `button` sits in its row of `buttons`: the first at the leading edge, the last at the trailing one, any
    /// other between them.
    static func alignment(of button: RecordingBarButton, in buttons: [RecordingBarButton]) -> Alignment {
        if button == buttons.first { .leading } else if button == buttons.last { .trailing } else { .center }
    }

    /// The band of the recording's length at `now`: the time since it began while it runs, the length on hold.
    static func lengthBand(_ phase: RecordingPhase, now: Date) -> DurationBand {
        DurationBand(seconds: Int(time(of: phase).elapsed(at: now).components.seconds))
    }

    /// What `button` does at `now`: writes it, Send with the band of the length, then runs the app's action.
    static func tap(
        _ button: RecordingBarButton,
        phase: RecordingPhase,
        now: Date,
        events: RecordingBarEvents,
        actions: RecordingBarActions
    ) {
        events.tapped(button, length: lengthBand(phase, now: now))
        switch button {
        case .delete: actions.onDelete()
        case .pause: actions.onPause?()
        case .resume: actions.onResume?()
        case .send: actions.onSend?()
        }
    }
}

/// The lengths a recording bar is drawn with, from its tokens over the theme.
struct RecordingBarMetrics: Hashable {
    /// The space around the bar's parts.
    let padding: CGFloat
    /// The space between its parts, and between its status and its buttons.
    let spacing: CGFloat

    /// The metrics of a recording bar with `tokens` in `theme`.
    init(_ tokens: RecordingBarTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}

/// What the log may say about what a recording bar shows: its phase's name, never its time.
struct RecordingBarSummary: Equatable {
    /// "held", "locked" or "paused".
    let name: String

    /// The summary of `phase`.
    init(_ phase: RecordingPhase) {
        name = switch phase {
        case .held: "held"
        case .locked: "locked"
        case .paused: "paused"
        }
    }
}

/// What a recording bar writes to the log, under "ui.recording-bar": its phase at debug and each button at info, Send
/// with a band of the length. Never the recording, its levels or its exact length.
struct RecordingBarEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.recording-bar"

    /// Events written to `log`, under the bar's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The bar appeared in the phase `summary` names.
    func appeared(_ summary: RecordingBarSummary) {
        log.debug("appeared phase=\(public: summary.name)")
    }

    /// The recording moved to the phase `summary` names.
    func changed(_ summary: RecordingBarSummary) {
        log.debug("changed phase=\(public: summary.name)")
    }

    /// The bar went: the recording was sent or thrown away.
    func disappeared() {
        log.debug("disappeared")
    }

    /// A person tapped `button`; Send writes the band of the recording's `length`.
    func tapped(_ button: RecordingBarButton, length: DurationBand) {
        if button == .send {
            log.info("\(public: button.logName) length=\(public: length.rawValue)")
        } else {
            log.info("\(public: button.logName)")
        }
    }
}
