import Foundation
import NamusKitChatUI
import NamusKitUI

/// What a row says about a message: what kind of item it is, for its icon and word, and a short part of its words.
///
/// The standard preview reads a message by itself (see ``init(_:)``). An app that knows more about its messages gives
/// an ``InboxModel`` its own, such as one that takes the kind and length NamusKitMedia described from the app's
/// `MediaDirectory`, as the conversation screens do, or reads polls carried in a message's part:
///
/// ```swift
/// // media: the app's MediaDirectory, which the conversation screens read too.
/// let inbox = InboxModel(service: service, directory: directory, files: files) { message in
///     var preview = MessagePreview(message)
///     preview.kind = ContentKind(message, media: media)
///     return preview
/// }
/// ```
///
/// The row shows the excerpt on one line: the inbox joins its lines with spaces and cuts it short, and never reads it
/// as a key to localise.
public struct MessagePreview: Sendable, Equatable {
    /// What kind of item the message is.
    public var kind: ContentKind
    /// A short part of its words, or its caption; nil for none, when the kind's word says enough.
    public var excerpt: String?

    /// Creates a preview.
    ///
    /// - Parameters:
    ///   - kind: What kind of item the message is; words by default.
    ///   - excerpt: A short part of its words; none by default.
    public init(kind: ContentKind = .text, excerpt: String? = nil) {
        self.kind = kind
        self.excerpt = excerpt
    }

    /// The preview a message gives by itself: its kind as the conversation screens show it, from NamusKitChatUI's
    /// `ContentKind(_:media:)` without media descriptions, and its words, or else its file's name.
    ///
    /// | Kind | Excerpt |
    /// |---|---|
    /// | ``NamusKitUI/ContentKind/deleted`` | none |
    /// | ``NamusKitUI/ContentKind/text`` | the words |
    /// | ``NamusKitUI/ContentKind/photo``, ``NamusKitUI/ContentKind/video(_:)`` | the words, as the caption |
    /// | any other file | the words, else the file's name |
    ///
    /// Words or a file name of nothing but white space count as none. A message doesn't say how long a clip is, so a
    /// video or a voice clip has no length here; an app whose media descriptions say so gives the model its own
    /// preview. A message with a part shows its words, the part's fallback.
    public init(_ message: MessageRecord) {
        let kind = ContentKind(message)
        let words = Self.nonBlank(message.body.text)
        switch kind {
        case .deleted:
            self.init(kind: kind)
        case .text, .photo, .video:
            self.init(kind: kind, excerpt: words)
        default:
            self.init(kind: kind, excerpt: words ?? message.body.attachments.first?.name.flatMap(Self.nonBlank))
        }
    }

    /// `text` when it holds more than white space; nil otherwise.
    private static func nonBlank(_ text: String) -> String? {
        text.contains(where: { !$0.isWhitespace }) ? text : nil
    }
}
