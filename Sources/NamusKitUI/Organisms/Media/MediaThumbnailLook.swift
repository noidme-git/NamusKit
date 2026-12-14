import NamusKitCore
import SwiftUI

/// What a media thumbnail reads as, what a view-once item shows, and what opening it does.
enum MediaThumbnailLook {
    /// The one thing VoiceOver's activation does: open the photo or the video.
    enum Action: Hashable, Sendable {
        case open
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
    static func shownWords(kind: MediaThumbnail.Kind, viewOnce: MediaThumbnail.ViewOnce) -> LocalizedStringResource {
        switch viewOnce {
        case .unopened: kind.words
        case .opened: openedWords
        }
    }

    /// What VoiceOver hears of a thumbnail of `kind`: its kind, then a video's length in words, or where a view-once
    /// item is; a button where a tap opens it.
    static func accessibility(kind: MediaThumbnail.Kind, viewOnce: MediaThumbnail.ViewOnce?) -> ViewAccessibility {
        let isOpenable = isOpenable(viewOnce: viewOnce)
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(kind.words)),
            value: value(kind: kind, viewOnce: viewOnce),
            traits: isOpenable ? .isButton : [],
            activation: isOpenable ? ViewAccessibility.ActionValue(Action.open) : nil
        )
    }

    /// What VoiceOver hears after a thumbnail's kind: where a view-once item is, or a video's length in words.
    private static func value(
        kind: MediaThumbnail.Kind,
        viewOnce: MediaThumbnail.ViewOnce?
    ) -> ViewAccessibility.Words? {
        switch (viewOnce, kind) {
        case (.unopened?, _): .kit(viewOnceWords)
        case (.opened?, _): .kit(openedWords)
        case (nil, .video(let length?)): .formatted(length, format: DurationFormat.spokenStyle)
        case (nil, _): nil
        }
    }

    /// What a tap does: writes it, by kind, then runs `onOpen`.
    static func open(
        kind: MediaThumbnail.Kind,
        viewOnce: MediaThumbnail.ViewOnce?,
        events: MediaThumbnailEvents,
        onOpen: () -> Void
    ) {
        events.opened(kind, isViewOnce: viewOnce != nil)
        onOpen()
    }
}

extension MediaThumbnail.Kind {
    /// The kind of content it is, as a quote of it names it.
    var contentKind: ContentKind {
        switch self {
        case .photo: .photo
        case .video(let length): .video(length)
        }
    }

    /// Its kit word, "Photo" or "Video".
    var words: LocalizedStringResource {
        switch self {
        case .photo: ContentKind.photoWords
        case .video: ContentKind.videoWords
        }
    }

    /// Its name in the log.
    var logName: String {
        switch self {
        case .photo: "photo"
        case .video: "video"
        }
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
    func opened(_ kind: MediaThumbnail.Kind, isViewOnce: Bool) {
        if isViewOnce {
            log.info("opened kind=\(public: kind.logName) viewOnce=true")
        } else {
            log.info("opened kind=\(public: kind.logName)")
        }
    }
}
