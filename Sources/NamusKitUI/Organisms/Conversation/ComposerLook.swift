import NamusKitCore
import SwiftUI

/// What a composer's buttons say and do, and when its camera shows: pure value code, and the seams its views go
/// through.
enum ComposerLook {
    /// A button of the composer's own.
    enum Button: Hashable, Sendable {
        /// Attach: the app offers photos, files, places and the like to send.
        case attach
        /// The camera: the app opens it, to send a photo or a video.
        case camera
    }

    /// The attach button's symbol.
    static let attachSymbol = "plus"
    /// The camera button's symbol.
    static let cameraSymbol = "camera"

    /// "Attach": the name of the button beside the field that offers things to send.
    static var attachWords: LocalizedStringResource {
        LocalizedStringResource(
            "Attach",
            bundle: #bundle,
            comment: """
                The name of the button beside a message being written that offers things to send with it, such as \
                photos, documents, a place or a contact.
                """
        )
    }

    /// Whether the camera button shows beside `text`: while nothing but spaces is typed. Once there are words, the
    /// field takes its room.
    static func showsCamera(_ text: String) -> Bool {
        text.allSatisfy(\.isWhitespace)
    }

    /// What a tap on `button` does: writes it, then runs the app's `action`.
    static func tap(_ button: Button, events: ComposerEvents, action: () -> Void) {
        switch button {
        case .attach: events.attachTapped()
        case .camera: events.cameraTapped()
        }
        action()
    }
}

/// What a composer writes to the log, under "ui.composer": its field's focus, as every field writes it; each tap on
/// attach and the camera; the app's accessory and a recording as they come and go; and whether it's read only. Never
/// the draft, its length, or what the accessory or the reason say.
struct ComposerEvents {
    private let log: Log

    /// The category its entries carry; its field writes its focus under it too.
    static let category = "ui.composer"

    /// Events written to `log`, under the composer's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped attach.
    func attachTapped() {
        log.info("attachTapped")
    }

    /// A person tapped the camera.
    func cameraTapped() {
        log.info("cameraTapped")
    }

    /// The app's accessory, such as a quote of the message replied to, showed or went, as `isShown` says.
    func accessoryChanged(isShown: Bool) {
        log.debug("accessory shown=\(isShown)")
    }

    /// A recording took the field's place, or gave it back, as `isShown` says.
    func recordingChanged(isShown: Bool) {
        log.debug("recording shown=\(isShown)")
    }

    /// The composer turned read only, showing the app's reason in place of its field, or back, as `isReadOnly` says.
    func readOnlyChanged(isReadOnly: Bool) {
        log.notice("readOnly on=\(isReadOnly)")
    }
}

/// A composer's padding, spacing and the lines its field grows to, where it's drawn: its tokens over the theme's, at
/// the density there.
struct ComposerMetrics: Hashable {
    /// The space around its parts.
    let padding: CGFloat
    /// The space between its parts.
    let spacing: CGFloat
    /// How many lines the field grows to, at least 1.
    let maximumLines: Int

    /// The metrics of a composer with `tokens` in `theme`.
    init(_ tokens: ComposerTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.xSmall)
        maximumLines = max(tokens.maximumLines ?? 6, 1)
    }
}
