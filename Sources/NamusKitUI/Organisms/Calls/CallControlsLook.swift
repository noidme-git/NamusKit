import NamusKitCore
import SwiftUI

/// What a call's controls show for each control, which they fill, when they hide, and their words: pure value code,
/// which writes nothing to the log.
enum CallControlsLook {
    /// A control's word and the SF Symbol over it.
    struct Face: Equatable {
        /// The word under the symbol, which VoiceOver and Voice Control use too.
        let title: LocalizedStringResource
        /// The SF Symbol over the word.
        let systemImage: String
    }

    /// The word and symbol of `control`.
    static func face(of control: CallControls.Control) -> Face {
        switch control {
        case .answer: Face(title: KitWords.accept, systemImage: "phone.fill")
        case .decline: Face(title: KitWords.decline, systemImage: "phone.down.fill")
        case .end: Face(title: endWords, systemImage: "phone.down.fill")
        case .mute: Face(title: muteWords, systemImage: "mic.slash.fill")
        case .speaker: Face(title: speakerWords, systemImage: "speaker.wave.2.fill")
        case .camera: Face(title: KitWords.camera, systemImage: "video.fill")
        case .flipCamera: Face(title: flipWords, systemImage: "arrow.triangle.2.circlepath.camera.fill")
        case .addParticipant: Face(title: addPeopleWords, systemImage: "person.badge.plus")
        case .callAgain: Face(title: callAgainWords, systemImage: "phone.fill")
        case .close: Face(title: KitWords.close, systemImage: "xmark")
        }
    }

    /// The tone `control`'s circle is filled in whatever its state: the answer's for Accept and Call again, the end's
    /// for Decline and End call, as `tokens` say; nil for the rest, whose circle is the floating control's surface, or
    /// the on tone of an action tile while a toggle is on.
    static func fill(of control: CallControls.Control, tokens: CallControlsTokens) -> Tone? {
        switch control {
        case .answer, .callAgain: tokens.answerTone ?? .success
        case .decline, .end: tokens.endTone ?? .danger
        case .mute, .speaker, .camera, .flipCamera, .addParticipant, .close: nil
        }
    }

    /// Whether `item` shows as the menu of where the sound goes: the speaker, while the app lists places for it.
    static func showsAudioMenu(for item: CallControls.Item, outputs: [CallControls.AudioOutput]) -> Bool {
        item.control == .speaker && !outputs.isEmpty
    }

    /// The symbol the audio menu shows: the chosen place's, or the speaker's while none is chosen.
    static func audioSymbol(outputs: [CallControls.AudioOutput]) -> String {
        outputs.first(where: \.isChosen)?.systemImage ?? face(of: .speaker).systemImage
    }

    /// The identifier of the place the sound goes, for the audio menu's checkmark; empty while none is chosen.
    static func chosenOutput(in outputs: [CallControls.AudioOutput]) -> String {
        outputs.first(where: \.isChosen)?.id ?? ""
    }

    /// Waits `idleTime` on `stopwatch`: true once it has passed, false where the wait was cancelled, as it is when a
    /// person uses a control, VoiceOver starts, or the controls hide first.
    static func idles(for idleTime: Duration, stopwatch: Stopwatch) async -> Bool {
        do {
            try await stopwatch.sleep(for: max(idleTime, .zero))
            return !Task.isCancelled
        } catch {
            return false
        }
    }

    /// Whether the controls wait to hide: while they show on a call whose app gave `isShown`, and only while nothing
    /// holds them. VoiceOver and Switch Control hold them, which need them on screen to reach them; so does keyboard
    /// focus on a tile, `isFocused`, which hiding would drop; and so does the audio menu while a person may be choosing
    /// in it, `isChoosing`: the system doesn't say when a menu opens or closes, so while the speaker is the menu, the
    /// controls stay.
    static func waitsToHide(
        isShown: Bool?,
        assistiveTechnologyRuns: Bool,
        isChoosing: Bool,
        isFocused: Bool
    ) -> Bool {
        isShown == true && !assistiveTechnologyRuns && !isChoosing && !isFocused
    }

    /// Whether hidden controls show again: when VoiceOver or Switch Control runs.
    static func showsAgain(isShown: Bool?, assistiveTechnologyRuns: Bool) -> Bool {
        isShown == false && assistiveTechnologyRuns
    }

    /// "Audio", keyed as the call controls': the word under the menu of where a call's sound goes. The English alone
    /// is a kind of content elsewhere.
    static var audioTitle: LocalizedStringResource {
        LocalizedStringResource(
            "call-controls.audio",
            defaultValue: "Audio",
            bundle: #bundle,
            comment: """
                The word under a call's button that opens a menu of where its sound goes, such as the phone's \
                earpiece, its loudspeaker or headphones, and VoiceOver's name for it.
                """
        )
    }

    /// "Mute", keyed as the call controls': the word under the toggle that turns a call's microphone off and on. The
    /// kit's shared "Mute" silences a video or a conversation's notifications, which some languages say in other words.
    static var muteWords: LocalizedStringResource {
        LocalizedStringResource(
            "call-controls.mute",
            defaultValue: "Mute",
            bundle: #bundle,
            comment: """
                The word under a call's toggle that turns the person's own microphone off and on, so the others on \
                the call stop hearing them, and VoiceOver's name for it: the microphone, never the call's sound.
                """
        )
    }

    /// "End call".
    private static var endWords: LocalizedStringResource {
        LocalizedStringResource(
            "End call",
            bundle: #bundle,
            comment: """
                The word under a call's button that hangs up, or stops a call still ringing at the other end, and \
                VoiceOver's name for it.
                """
        )
    }

    /// "Speaker".
    private static var speakerWords: LocalizedStringResource {
        LocalizedStringResource(
            "Speaker",
            bundle: #bundle,
            comment: """
                The word under a call's toggle that puts its sound on the device's loudspeaker, and VoiceOver's name \
                for it: the loudspeaker, never a person speaking.
                """
        )
    }

    /// "Flip".
    private static var flipWords: LocalizedStringResource {
        LocalizedStringResource(
            "Flip",
            bundle: #bundle,
            comment: """
                The word under a call's button that switches between the front and back cameras, and VoiceOver's \
                name for it.
                """
        )
    }

    /// "Add people".
    private static var addPeopleWords: LocalizedStringResource {
        LocalizedStringResource(
            "Add people",
            bundle: #bundle,
            comment: """
                The word under a call's button that asks someone else to join the call, and VoiceOver's name for it.
                """
        )
    }

    /// "Call again".
    private static var callAgainWords: LocalizedStringResource {
        LocalizedStringResource(
            "Call again",
            bundle: #bundle,
            comment: """
                The word under the button that calls the same person again, on the screen after a call that didn't \
                happen or dropped.
                """
        )
    }
}

/// The space between a call's tiles, from the tokens over the theme's, and around them, from the theme's.
struct CallControlsMetrics {
    /// The space between the tiles, across and down.
    let spacing: CGFloat
    /// The least space between the tiles of one row, which draws them closer before they wrap: the theme's extra
    /// small space, or the spacing where that's less.
    let minimumSpacing: CGFloat
    /// The space at the row's sides, inside the scrim over a video: the theme's small space, so the row keeps most of
    /// the width the screen gives it, inside the screen's own margins.
    let sidePadding: CGFloat
    /// The space above and below the tiles, inside the scrim over a video: the theme's large space.
    let endPadding: CGFloat

    /// The metrics `tokens` give in `theme`.
    init(_ tokens: CallControlsTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.densityLength(tokens.spacing, otherwise: theme.spacing.large, in: theme)
        minimumSpacing = min(theme.spacing.xSmall, spacing)
        sidePadding = theme.spacing.small
        endPadding = theme.spacing.large
    }
}
