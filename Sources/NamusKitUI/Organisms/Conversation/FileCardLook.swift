import NamusKitCore
import SwiftUI

/// What a file's card shows, what VoiceOver hears of it, and what its tap does: pure value code, and the seam its view
/// goes through.
enum FileCardLook {
    /// The one thing VoiceOver's activation does: open the file.
    enum Action: Hashable, Sendable {
        /// Open the file, as a tap on the card does.
        case open
    }

    /// Whether the transfer's control shows: until the file is on the device, whichever way it goes.
    static func showsTransfer(_ transfer: TransferState) -> Bool {
        transfer != .complete
    }

    /// What VoiceOver hears of the card: one button by the file's name, with the line about it, such as its type, its
    /// pages and its size, as its value; a double tap opens it, and Voice Control answers to the name.
    static func accessibility(name: String, detail: Text?) -> ViewAccessibility {
        let name = ViewAccessibility.Words.given(Text(verbatim: name))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(name),
            value: detail.map(ViewAccessibility.Words.given),
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Action.open),
            inputLabels: [name]
        )
    }

    /// What a tap on the card does: writes it, then runs the app's `onOpen`, such as showing the file in Quick Look.
    static func open(events: FileCardEvents, onOpen: () -> Void) {
        events.opened()
        onOpen()
    }
}

/// What a file's card writes to the log, under "ui.file-card": each tap that opens the file. Never its name, its type
/// or its size; the transfer's control writes its own.
struct FileCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.file-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened the file.
    func opened() {
        log.info("opened")
    }
}

/// The space between a file card's parts where it's drawn: the file card tokens over the theme's, at the density there.
struct FileCardSpacing: Hashable {
    /// The space between the symbol, the words and the transfer's control.
    let spacing: CGFloat

    /// The spacing of a card with `tokens` in `theme`.
    init(_ tokens: FileCardTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}
