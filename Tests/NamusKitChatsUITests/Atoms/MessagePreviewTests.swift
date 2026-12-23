import Foundation
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitUI
import Testing

/// A message's standard preview: deleted, words, or its first attachment's kind by content type, with its words as the
/// caption.
struct MessagePreviewTests {
    let chat = ConversationRecord.ID.group("preview")

    func message(
        _ text: String,
        attachments: [MessageRecord.Attachment] = [],
        isDeleted: Bool = false
    ) -> MessageRecord {
        Sample.incoming(text, in: chat, from: Cast.ana, at: 0, attachments: attachments, isDeleted: isDeleted)
    }

    func file(_ contentType: String, name: String? = nil) -> MessageRecord.Attachment {
        MessageRecord.Attachment(reference: "ref", contentType: contentType, name: name)
    }

    @Test func wordsAloneAreText() {
        #expect(MessagePreview(message("See you at 8")) == MessagePreview(kind: .text, excerpt: "See you at 8"))
    }

    @Test func blankWordsHaveNoExcerpt() {
        #expect(MessagePreview(message(" \n\t ")) == MessagePreview(kind: .text, excerpt: nil))
        #expect(MessagePreview(message("")) == MessagePreview(kind: .text, excerpt: nil))
    }

    @Test func aDeletedMessageSaysSoWhateverItHeld() {
        let deleted = message("gone", attachments: [file("image/jpeg")], isDeleted: true)
        #expect(MessagePreview(deleted) == MessagePreview(kind: .deleted, excerpt: nil))
    }

    @Test(arguments: [
        ("image/jpeg", ContentKind.photo),
        ("IMAGE/HEIC", .photo),
        ("video/mp4", .video(nil)),
        ("Video/QuickTime; codecs=hvc1", .video(nil)),
        ("audio/mp4", .voice(nil)),
        ("text/vcard", .contact),
        ("text/x-vcard; charset=utf-8", .contact),
        ("text/directory", .contact),
        ("image/svg+xml", .document),
        ("Image/SVG+XML; charset=utf-8", .document),
        ("image", .document),
        ("image/", .document),
        ("audio", .document),
        ("application/pdf", .document),
        ("text/plain", .document),
        ("", .document),
        ("nonsense", .document),
        ("image /jpeg", .document),
        ("image/ jpeg", .document),
        ("image/ svg+xml", .document),
        ("text /vcard", .document)
    ])
    func attachmentsGiveTheirKindByContentType(contentType: String, kind: ContentKind) {
        #expect(MessagePreview(message("", attachments: [file(contentType)])).kind == kind)
    }

    @Test func anAudioFileWithANameIsAudioNamedByItsFile() {
        let song = message("", attachments: [file("audio/mpeg", name: "Track 1.mp3")])
        #expect(MessagePreview(song) == MessagePreview(kind: .audio, excerpt: "Track 1.mp3"))
    }

    @Test func aRecordedClipWithoutANameIsAVoiceMessage() {
        let clip = message("", attachments: [file("audio/aac", name: "  ")])
        #expect(MessagePreview(clip) == MessagePreview(kind: .voice(nil), excerpt: nil))
    }

    @Test func wordsAreTheCaptionOfMedia() {
        let photo = message("Sunset", attachments: [file("image/png")])
        #expect(MessagePreview(photo) == MessagePreview(kind: .photo, excerpt: "Sunset"))
    }

    @Test func aDocumentWithoutWordsShowsItsName() {
        let document = message("", attachments: [file("application/pdf", name: "Tickets.pdf")])
        #expect(MessagePreview(document) == MessagePreview(kind: .document, excerpt: "Tickets.pdf"))
        let captioned = message("Our tickets", attachments: [file("application/pdf", name: "Tickets.pdf")])
        #expect(MessagePreview(captioned).excerpt == "Our tickets")
    }

    @Test func aMessageWithAPartShowsItsWords() {
        var offer = message("Offered 500")
        offer.body.part = MessageRecord.Part(kind: "offer", version: 1, payload: Data([1, 2]))
        #expect(MessagePreview(offer) == MessagePreview(kind: .text, excerpt: "Offered 500"))
    }

    @Test func theFirstAttachmentDecides() {
        let mixed = message("", attachments: [file("video/mp4"), file("image/jpeg")])
        #expect(MessagePreview(mixed).kind == .video(nil))
    }
}
