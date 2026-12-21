import SwiftUI

extension ContentKind {
    /// The symbol a quote, a list row or a notification shows for this kind of content: nil for text, which shows its
    /// own words; an app's own kind's symbol for ``custom(systemImage:title:)``.
    var systemImage: String? {
        switch self {
        case .text: nil
        case .photo: "camera.fill"
        case .video: "video.fill"
        case .voice: "mic.fill"
        case .audio: "headphones"
        case .document: "doc.fill"
        case .location: "mappin.and.ellipse"
        case .liveLocation: "location.fill"
        case .contact: "person.crop.circle.fill"
        case .poll: "chart.bar.fill"
        case .sticker: "face.smiling"
        case .deleted: "nosign"
        case .custom(let systemImage, _): systemImage
        }
    }

    /// The length of a video or a voice message, where the app has it.
    var length: Duration? {
        switch self {
        case .video(let length), .voice(let length): length
        default: nil
        }
    }

    /// What VoiceOver reads of an item of this kind with `excerpt`, in order, wherever the item is named, as a quote of
    /// it or a list row: text's excerpt alone; else the word for the kind, whose symbol VoiceOver doesn't read, then
    /// the excerpt, or without one the length in words, as "Photo, Sunset" or "Voice message, 42 seconds".
    func spokenParts(excerpt: Text?) -> [Text] {
        if case .text = self, let excerpt {
            return [excerpt]
        }
        let detail = excerpt ?? length.map { Text($0, format: DurationFormat.spokenStyle) }
        return [shownWords] + [detail].compactMap(\.self)
    }

    /// What's shown for this kind of content where there's no excerpt: the kit's word, or an app's own kind's title.
    var shownWords: Text {
        if case .custom(_, let title) = self {
            return title
        }
        return kitWords.map { Text($0) } ?? Text(verbatim: "")
    }

    /// The kit's word for this kind of content, such as "Photo", keyed so each noun keeps a translation of its own; nil
    /// for an app's own kind, which brings its title.
    var kitWords: LocalizedStringResource? {
        switch self {
        case .text:
            LocalizedStringResource(
                "content-kind.text",
                defaultValue: "Message",
                bundle: #bundle,
                comment: "An item that holds words, as a quote of it or a list row names it."
            )
        case .photo:
            Self.photoWords
        case .video:
            Self.videoWords
        case .audio:
            LocalizedStringResource(
                "content-kind.audio",
                defaultValue: "Audio",
                bundle: #bundle,
                comment: "A sound recording or a song, as a quote of one or a list row names it."
            )
        case .document:
            LocalizedStringResource(
                "content-kind.document",
                defaultValue: "Document",
                bundle: #bundle,
                comment: "A file, such as a PDF, as a quote of one or a list row names it: a noun."
            )
        case .location:
            LocalizedStringResource(
                "content-kind.location",
                defaultValue: "Location",
                bundle: #bundle,
                comment: "A place someone shared, as a quote of it or a list row names it."
            )
        case .liveLocation:
            LocalizedStringResource(
                "content-kind.live-location",
                defaultValue: "Live location",
                bundle: #bundle,
                comment: "Where someone is, shared as they move, as a quote of it or a list row names it."
            )
        case .contact:
            LocalizedStringResource(
                "content-kind.contact",
                defaultValue: "Contact",
                bundle: #bundle,
                comment: "A person's details someone shared, as a quote of them or a list row names them: a noun."
            )
        case .poll:
            LocalizedStringResource(
                "content-kind.poll",
                defaultValue: "Poll",
                bundle: #bundle,
                comment: "A question with options people vote on, as a quote of it or a list row names it: a noun."
            )
        case .sticker:
            LocalizedStringResource(
                "content-kind.sticker",
                defaultValue: "Sticker",
                bundle: #bundle,
                comment: "A picture sent on its own, as a quote of one or a list row names it."
            )
        case .deleted:
            Self.deletedWords
        case .voice:
            KitWords.voiceMessage
        case .custom:
            nil
        }
    }

    /// "Photo": a photo, as its thumbnail, a quote of it or a list row names it, and as VoiceOver names a photo shown
    /// full screen that has no words of its own.
    static var photoWords: LocalizedStringResource {
        LocalizedStringResource(
            "content-kind.photo",
            defaultValue: "Photo",
            bundle: #bundle,
            comment: """
                A photo, as its thumbnail in a conversation, a quote of one or a list row names it, and as VoiceOver \
                names a photo shown full screen that has no words of its own.
                """
        )
    }

    /// "This message was deleted": what a quote, a list row or the item's own bubble shows in place of an item its
    /// author deleted.
    static var deletedWords: LocalizedStringResource {
        LocalizedStringResource(
            "content-kind.deleted",
            defaultValue: "This message was deleted",
            bundle: #bundle,
            comment: "What a quote or a list row shows in place of an item its author deleted."
        )
    }

    /// "Video": a video, as its thumbnail, a quote of it or a list row names it.
    static var videoWords: LocalizedStringResource {
        LocalizedStringResource(
            "content-kind.video",
            defaultValue: "Video",
            bundle: #bundle,
            comment: "A video, as its thumbnail in a conversation, a quote of one or a list row names it."
        )
    }
}
