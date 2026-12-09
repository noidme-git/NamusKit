import NamusKitChatUI
import NamusKitMedia
import NamusKitMessaging
import NamusKitUI
import Testing

/// An attachment's kind comes from NamusKitMedia's description when the app has one, and from its content type
/// otherwise; a message's from its first attachment.
struct ContentKindTests {
    @Test(
        "A content type names its kind, whatever its case and parameters",
        arguments: [
            ("image/jpeg", ContentKind.photo),
            ("Image/HEIC", .photo),
            ("image/png; q=1", .photo),
            ("image/svg+xml", .document),
            ("video/mp4", .video(nil)),
            ("VIDEO/quicktime", .video(nil)),
            ("audio/mp4", .audio),
            ("audio/mpeg;codecs=mp3", .audio),
            ("text/vcard", .contact),
            ("text/x-vcard", .contact),
            ("text/directory", .contact),
            ("text/plain", .document),
            ("application/pdf", .document),
            ("image", .document),
            ("image/", .document),
            ("", .document),
            ("  video/mp4 ", .video(nil))
        ]
    )
    func contentTypes(contentType: String, kind: ContentKind) {
        #expect(ContentKind(Attachment(reference: "file", contentType: contentType)) == kind)
    }

    @Test("A description's kind decides, with its length")
    func descriptorDecides() throws {
        let file = Attachment(reference: "file", contentType: "audio/mp4")
        let voice = try descriptor(.voiceNote, duration: .seconds(42))
        #expect(ContentKind(file, descriptor: voice) == .voice(.seconds(42)))
        #expect(ContentKind(file, descriptor: try descriptor(.voiceNote)) == .voice(nil))
        let video = try descriptor(.video, duration: .milliseconds(1_500))
        #expect(ContentKind(file, descriptor: video) == .video(.milliseconds(1_500)))
        #expect(ContentKind(file, descriptor: try descriptor(.photo)) == .photo)
    }

    @Test("A kind an app added leaves it to the content type")
    func customKindFallsBack() throws {
        let sticker = MediaKind(rawValue: 200)
        let file = Attachment(reference: "file", contentType: "image/webp")
        #expect(ContentKind(file, descriptor: try descriptor(sticker)) == .photo)
    }

    @Test("A message's kind is its first attachment's, words alone are text, and a deleted one is deleted")
    func messageKind() throws {
        let photo = Attachment(reference: "photo", contentType: "image/jpeg")
        let voice = Attachment(reference: "voice", contentType: "audio/mp4")
        #expect(ContentKind(incoming("Hello")) == .text)
        #expect(ContentKind(incoming("", attachments: [photo, voice])) == .photo)
        #expect(ContentKind(incoming("A caption", attachments: [voice])) == .audio)
        let media = TestMedia(descriptors: ["voice": try descriptor(.voiceNote, duration: .seconds(3))])
        #expect(ContentKind(incoming("", attachments: [voice]), media: media) == .voice(.seconds(3)))
        #expect(ContentKind(incoming("", attachments: [photo], isDeleted: true)) == .deleted)
    }
}
