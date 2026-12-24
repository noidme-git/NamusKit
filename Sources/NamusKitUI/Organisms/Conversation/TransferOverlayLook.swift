import NamusKitCore
import SwiftUI

/// What a transfer overlay shows for a state and what VoiceOver hears of it: pure value code, which writes nothing to
/// the log.
struct TransferOverlayLook: Equatable {
    /// What the overlay's button does.
    enum Action: String, Hashable, Sendable, CaseIterable {
        /// Start the transfer: download, or send.
        case start
        /// Stop it while it waits or moves.
        case cancel
        /// Try a failed transfer again.
        case retry
    }

    /// A state as the log writes it: its kind, and for a moving transfer, the quarter of its progress, so a transfer
    /// writes once for each quarter, not for each step.
    enum Phase: Hashable {
        /// Not started yet.
        case notStarted
        /// Waiting its turn.
        case waiting
        /// Moving, in a quarter from 0 to 3, or nil while the app can't say how far.
        case transferring(quarter: Int?)
        /// Failed.
        case failed
        /// Stopped.
        case cancelled
        /// Done.
        case complete

        /// The phase of `state`.
        init(_ state: TransferState) {
            switch state.resolved {
            case .notStarted: self = .notStarted
            case .waiting: self = .waiting
            case .transferring(let progress): self = .transferring(quarter: progress.map { min(Int($0 * 4), 3) })
            case .failed: self = .failed
            case .cancelled: self = .cancelled
            case .complete: self = .complete
            }
        }

        /// Whether the transfer is under way: waiting its turn, or moving. Not started, failed, stopped and done are
        /// at rest.
        var isUnderWay: Bool {
            switch self {
            case .waiting, .transferring: true
            case .notStarted, .failed, .cancelled, .complete: false
            }
        }

        /// The phase's name, as the log writes it.
        var name: String {
            switch self {
            case .notStarted: "notStarted"
            case .waiting: "waiting"
            case .transferring: "transferring"
            case .failed: "failed"
            case .cancelled: "cancelled"
            case .complete: "complete"
            }
        }
    }

    /// The button: its symbol, its name and what it does.
    struct Button: Equatable {
        /// Its SF Symbol.
        let systemImage: String
        /// Its name, which VoiceOver reads and Voice Control answers to.
        let name: LocalizedStringResource
        /// What it does.
        let action: Action
    }

    /// The ring around the button.
    enum Ring: Equatable {
        /// No ring.
        case absent
        /// A turning ring, while the app can't say how far it's gone.
        case turning
        /// A ring filled to how far it's gone, from 0 to 1.
        case filling(Double)
    }

    /// The button shown; nil once the transfer is complete.
    let button: Button?
    /// The ring around the button.
    let ring: Ring
    /// What VoiceOver reads after the button's name: the size, how far it's gone, or that it's waiting.
    let value: ViewAccessibility.Words?

    /// What the overlay shows for `state`, going `direction`.
    init(state: TransferState, direction: TransferOverlay.Direction) {
        let isDownload = direction == .download
        switch state.resolved {
        case .notStarted(let byteCount):
            button = Button(
                systemImage: isDownload ? "arrow.down" : "arrow.up",
                name: isDownload ? Self.download : Self.send,
                action: .start
            )
            ring = .absent
            value = byteCount.map { .formatted(Int64($0), format: ByteCountFormatStyle(style: .file)) }
        case .cancelled:
            button = Button(
                systemImage: isDownload ? "arrow.down" : "arrow.up",
                name: isDownload ? Self.download : Self.send,
                action: .start
            )
            ring = .absent
            value = nil
        case .waiting:
            button = Button(systemImage: "xmark", name: Self.cancelName(isDownload), action: .cancel)
            ring = .turning
            value = .kit(Self.waiting)
        case .transferring(let progress):
            button = Button(systemImage: "xmark", name: Self.cancelName(isDownload), action: .cancel)
            ring = progress.map(Ring.filling) ?? .turning
            value = progress.map(PercentReading.spokenValue) ?? InProgressAnnouncement.value
        case .failed:
            button = Button(systemImage: "arrow.clockwise", name: KitWords.tryAgain, action: .retry)
            ring = .absent
            value = nil
        case .complete:
            button = nil
            ring = .absent
            value = nil
        }
    }

    /// What VoiceOver hears of the overlay: one button, by its name and value; a double tap does what it shows, and
    /// Voice Control answers to its name. Its parts are left out.
    var accessibility: ViewAccessibility {
        guard let button else { return .hidden }
        let name = ViewAccessibility.Words.kit(button.name)
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(name),
            value: value,
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(button.action),
            inputLabels: [name]
        )
    }

    /// The words to announce as a transfer moves from `previous` to `phase`: that it finished, or failed; nil for any
    /// other change.
    static func announcement(
        from previous: Phase,
        to phase: Phase,
        direction: TransferOverlay.Direction
    ) -> LocalizedStringResource? {
        guard previous != phase else { return nil }
        let isDownload = direction == .download
        switch phase {
        case .complete: return isDownload ? downloadComplete : sendingComplete
        case .failed: return isDownload ? downloadFailed : sendingFailed
        default: return nil
        }
    }

    /// "Cancel Download", or "Cancel Sending" for what the person sends.
    static func cancelName(_ isDownload: Bool) -> LocalizedStringResource {
        isDownload ? cancelDownload : cancelSending
    }

    /// "Download".
    static var download: LocalizedStringResource {
        LocalizedStringResource(
            "Download",
            bundle: #bundle,
            comment: "The name of the button over a photo, video or file that downloads it; read with its size."
        )
    }

    /// "Send".
    static var send: LocalizedStringResource {
        KitWords.send
    }

    /// "Cancel Download".
    static var cancelDownload: LocalizedStringResource {
        LocalizedStringResource(
            "Cancel Download",
            bundle: #bundle,
            comment: "The name of the button over a photo, video or file that stops it downloading."
        )
    }

    /// "Cancel Sending".
    static var cancelSending: LocalizedStringResource {
        LocalizedStringResource(
            "Cancel Sending",
            bundle: #bundle,
            comment: "The name of the button over a photo, video or file the person sends that stops it sending."
        )
    }

    /// "Waiting".
    static var waiting: LocalizedStringResource {
        LocalizedStringResource(
            "Waiting",
            bundle: #bundle,
            comment: "VoiceOver's value for a photo, video or file waiting its turn to download or send."
        )
    }

    /// "Download complete".
    static var downloadComplete: LocalizedStringResource {
        LocalizedStringResource(
            "Download complete",
            bundle: #bundle,
            comment: "What VoiceOver announces when a photo, video or file finishes downloading."
        )
    }

    /// "Download failed".
    static var downloadFailed: LocalizedStringResource {
        LocalizedStringResource(
            "Download failed",
            bundle: #bundle,
            comment: "What VoiceOver announces when a photo, video or file fails to download."
        )
    }

    /// "Sending complete".
    static var sendingComplete: LocalizedStringResource {
        LocalizedStringResource(
            "Sending complete",
            bundle: #bundle,
            comment: "What VoiceOver announces when a photo, video or file the person sends finishes sending."
        )
    }

    /// "Sending failed".
    static var sendingFailed: LocalizedStringResource {
        LocalizedStringResource(
            "Sending failed",
            bundle: #bundle,
            comment: "What VoiceOver announces when a photo, video or file the person sends fails to send."
        )
    }
}

/// Whether a transfer overlay speaks for its transfer: from a person's tap on its button until the transfer comes to
/// rest, so VoiceOver hears the end of a transfer the person started, stopped or tried again, and never of one the app
/// runs on its own, such as photos it downloads as they arrive.
struct TransferFollowing: Equatable {
    /// Whether a person acted on the transfer since it last came to rest.
    private(set) var isFollowing = false

    /// A person tapped the overlay's button: download, send, stop or try again.
    mutating func tapped() {
        isFollowing = true
    }

    /// Follows the transfer from `previous` into `phase`, going `direction`: the words to announce where a person
    /// acted on it and it finished or failed, nil otherwise. Once it comes to rest, it no longer follows it.
    mutating func step(
        from previous: TransferOverlayLook.Phase,
        to phase: TransferOverlayLook.Phase,
        direction: TransferOverlay.Direction
    ) -> LocalizedStringResource? {
        defer {
            if !phase.isUnderWay {
                isFollowing = false
            }
        }
        guard isFollowing else { return nil }
        return TransferOverlayLook.announcement(from: previous, to: phase, direction: direction)
    }
}

/// What a transfer overlay writes to the log, under "ui.transfer-overlay": each tap, and each change of state, a
/// moving transfer once for each quarter of its progress. Never the file, its name or its size.
struct TransferOverlayEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.transfer-overlay"

    /// Events written to `log`, under the transfer overlay's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the button that does `action`, for a transfer going `direction`.
    func tapped(_ action: TransferOverlayLook.Action, direction: TransferOverlay.Direction) {
        switch action {
        case .start: log.info(direction == .download ? "downloadTapped" : "sendTapped")
        case .cancel: log.info("cancelTapped")
        case .retry: log.info("retryTapped")
        }
    }

    /// The transfer moved to `phase`.
    func phaseChanged(_ phase: TransferOverlayLook.Phase) {
        if case .transferring(let quarter?) = phase {
            log.debug("stateChanged state=transferring quarter=\(quarter)")
        } else {
            log.debug("stateChanged state=\(public: phase.name)")
        }
    }
}

/// What a transfer's control sits on: a picture, which it reads over on the theme's shade, or a card, such as a
/// file's, where it needs none.
enum TransferBackdrop: Sendable, Hashable {
    /// A photo or a video: the button floats over media, on the shade.
    case media
    /// A card's surface, `spacing` after the card's other parts: a tinted button, without the shade.
    case card(spacing: CGFloat)

    /// How the control's button is drawn on this backdrop.
    var buttonStyle: IconButton.Style {
        switch self {
        case .media: .floating(over: .media)
        case .card: .secondary
        }
    }

    /// Whether the control sits on the theme's shade over media.
    var isShaded: Bool {
        self == .media
    }

    /// The space before the control while it draws one: a card's spacing after its other parts; none over media,
    /// where it sits on the picture. Once the transfer is complete the control draws nothing and takes no room, this
    /// space included.
    var spacing: CGFloat {
        switch self {
        case .media: 0
        case .card(let spacing): spacing
        }
    }
}
