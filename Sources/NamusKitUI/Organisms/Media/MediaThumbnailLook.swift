import NamusKitCore
import SwiftUI

/// What a media thumbnail reads as, what a view-once item shows, and what opening it does.
enum MediaThumbnailLook {
    /// What VoiceOver asks of a thumbnail: its activation opens the photo or the video; "Try Again" loads a picture
    /// that failed to load.
    enum Action: Hashable, Sendable {
        case open
        case retry
    }

    /// "View once": what VoiceOver adds to a view-once item that hasn't been opened.
    static var viewOnceWords: LocalizedStringResource {
        LocalizedStringResource(
            "View once",
            bundle: #bundle,
            comment: "Said of a photo or a video in a conversation that can be opened only one time, until it is."
        )
    }

    /// "Opened": what a view-once item shows, and VoiceOver reads, once it's been opened.
    static var openedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Opened",
            bundle: #bundle,
            comment: "Shown in place of a photo or a video that could be opened only one time, once it has been."
        )
    }

    /// The time line at a thumbnail's corner, from its `date`, `status` and `flags`: over the picture, on the theme's
    /// shade over media; after a view-once item's words, which have no picture behind them, not. Nil without a date.
    @MainActor
    static func timestamp(
        _ date: Date?,
        status: DeliveryStatus?,
        flags: TimestampLine.Flags,
        viewOnce: MediaThumbnail.ViewOnce?
    ) -> TimestampLine? {
        date.map { TimestampLine($0, status: status, flags: flags, onMedia: viewOnce == nil) }
    }

    /// The mark a thumbnail of `kind` shows over its picture, its kind's own (``GalleryItem/Kind/markSymbol``): a
    /// video's play mark, a turntable's 360° symbol, a model's AR symbol, once its transfer is complete, since until
    /// then there's nothing to open; nil for a photo, and while the transfer goes on.
    static func markSymbol(kind: GalleryItem.Kind, transfer: TransferState) -> String? {
        transfer == .complete ? kind.markSymbol : nil
    }

    /// Whether a tap opens an item: any but a view-once item already opened.
    static func isOpenable(viewOnce: MediaThumbnail.ViewOnce?) -> Bool {
        viewOnce != .opened
    }

    /// The symbol a view-once item shows: a "1" before it's opened, a dashed circle after.
    static func viewOnceSymbol(_ viewOnce: MediaThumbnail.ViewOnce) -> String {
        switch viewOnce {
        case .unopened: "1.circle"
        case .opened: "circle.dashed"
        }
    }

    /// The words a view-once item shows: its kind before it's opened, "Opened" after.
    static func shownWords(kind: GalleryItem.Kind, viewOnce: MediaThumbnail.ViewOnce) -> Text {
        switch viewOnce {
        case .unopened: kind.title
        case .opened: Text(openedWords)
        }
    }

    /// What VoiceOver hears of a thumbnail of `kind` showing its picture as `picture` reads it, then its `time`'s
    /// words, which ``TimestampLineLook/spokenWords(_:status:flags:calendar:timeZone:)`` gives: one button, read as
    /// ``GalleryItemReading`` reads a photo or a video, as "Video, A beach, 1 minute, 2 seconds", then the time, its
    /// marks and status; with "Try Again" among its actions once the picture failed to load.
    static func accessibility(
        kind: GalleryItem.Kind,
        picture: LoadedImageReading,
        time: [Text] = []
    ) -> ViewAccessibility {
        let reading = GalleryItemReading(kind: kind, picture: picture)
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(reading.label),
            value: SpokenList.joined(reading.words + time).map { .given($0) },
            traits: .isButton,
            activation: ViewAccessibility.ActionValue(Action.open),
            actions: reading.actions(retry: Action.retry)
        )
    }

    /// What VoiceOver hears of a view-once item of `kind`: one element, by its kind, then "View once" or "Opened",
    /// never its picture's words, then its `time`'s words; a button until it's opened.
    static func accessibility(
        kind: GalleryItem.Kind,
        viewOnce: MediaThumbnail.ViewOnce,
        time: [Text] = []
    ) -> ViewAccessibility {
        let isOpenable = isOpenable(viewOnce: viewOnce)
        let state = Text(viewOnce == .unopened ? viewOnceWords : openedWords)
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(kind.name),
            value: SpokenList.joined([state] + time).map { .given($0) },
            traits: isOpenable ? .isButton : [],
            activation: isOpenable ? ViewAccessibility.ActionValue(Action.open) : nil
        )
    }

    /// What a tap does: writes it, by kind, then runs `onOpen`.
    static func open(
        kind: GalleryItem.Kind,
        viewOnce: MediaThumbnail.ViewOnce?,
        events: MediaThumbnailEvents,
        onOpen: () -> Void
    ) {
        events.opened(kind, isViewOnce: viewOnce != nil)
        onOpen()
    }
}

/// What a media thumbnail writes to the log, under "ui.media-thumbnail": each time a person opens it, by kind. Never
/// the image or what it shows.
struct MediaThumbnailEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.media-thumbnail"

    /// Events written to `log`, under the media thumbnail's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person opened a thumbnail of `kind`, view once where `isViewOnce`.
    func opened(_ kind: GalleryItem.Kind, isViewOnce: Bool) {
        if isViewOnce {
            log.info("opened kind=\(public: kind.logName) viewOnce=true")
        } else {
            log.info("opened kind=\(public: kind.logName)")
        }
    }
}
