import NamusKitChatUI
import NamusKitMedia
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
            ("audio/mp4", .voice(nil)),
            ("audio/mpeg;codecs=mp3", .voice(nil)),
            ("text/vcard", .contact),
            ("text/x-vcard", .contact),
            ("text/directory", .contact),
            ("text/plain", .document),
            ("application/pdf", .document),
            ("image", .document),
            ("image/", .document),
            ("", .document),
            ("  video/mp4 ", .video(nil)),
            ("image /jpeg", .document),
            ("image/ jpeg", .document),
            ("image/ svg+xml", .document),
            ("text /vcard", .document)
        ]
    )
    func contentTypes(contentType: String, kind: ContentKind) {
        #expect(ContentKind(MessageRecord.Attachment(reference: "file", contentType: contentType)) == kind)
    }

    @Test("Audio without a file name is a voice clip, and with one a sound file")
    func audioByFileName() {
        #expect(ContentKind(MessageRecord.Attachment(reference: "file", contentType: "audio/mp4")) == .voice(nil))
        let unnamed = MessageRecord.Attachment(reference: "file", contentType: "audio/mp4", name: " \n")
        #expect(ContentKind(unnamed) == .voice(nil))
        let song = MessageRecord.Attachment(reference: "file", contentType: "audio/mpeg", name: "Song.mp3")
        #expect(ContentKind(song) == .audio)
    }

    @Test("A file name changes nothing but audio's kind")
    func fileNameElsewhere() {
        let named = { (type: String) in
            ContentKind(MessageRecord.Attachment(reference: "file", contentType: type, name: "file"))
        }
        #expect(named("image/jpeg") == .photo)
        #expect(named("video/mp4") == .video(nil))
        #expect(named("text/vcard") == .contact)
        #expect(named("application/pdf") == .document)
    }

    @Test("A description that agrees with the content type decides, with its length")
    func descriptorDecides() throws {
        let clip = MessageRecord.Attachment(reference: "file", contentType: "audio/mp4", name: "Clip.m4a")
        let voice = try descriptor(.voiceNote, duration: .seconds(42))
        #expect(ContentKind(clip, descriptor: voice) == .voice(.seconds(42)))
        #expect(ContentKind(clip, descriptor: try descriptor(.voiceNote)) == .voice(nil))
        let movie = MessageRecord.Attachment(reference: "file", contentType: "video/quicktime")
        let video = try descriptor(.video, duration: .milliseconds(1_500))
        #expect(ContentKind(movie, descriptor: video) == .video(.milliseconds(1_500)))
        let picture = MessageRecord.Attachment(reference: "file", contentType: "image/heic")
        #expect(ContentKind(picture, descriptor: try descriptor(.photo)) == .photo)
    }

    @Test(
        "A description that disagrees with the content type gives way to it, so no file passes for a picture",
        arguments: [
            ("image/svg+xml", MediaKind.photo, ContentKind.document),
            ("application/pdf", .photo, .document),
            ("text/html", .photo, .document),
            ("application/pdf", .video, .document),
            ("image/jpeg", .video, .photo),
            ("audio/mp4", .photo, .voice(nil)),
            ("video/mp4", .voiceNote, .video(nil)),
            ("image/png", .voiceNote, .photo),
            ("application/octet-stream", .voiceNote, .document)
        ]
    )
    func mismatchedDescriptor(contentType: String, kind: MediaKind, expected: ContentKind) throws {
        let file = MessageRecord.Attachment(reference: "file", contentType: contentType)
        #expect(ContentKind(file, descriptor: try descriptor(kind, duration: .seconds(3))) == expected)
    }

    @Test("A kind an app added leaves it to the content type")
    func customKindFallsBack() throws {
        let sticker = MediaKind(rawValue: 200)
        let file = MessageRecord.Attachment(reference: "file", contentType: "image/webp")
        #expect(ContentKind(file, descriptor: try descriptor(sticker)) == .photo)
    }

    @Test("A message's kind is its first attachment's, words alone are text, and a deleted one is deleted")
    func messageKind() throws {
        let photo = MessageRecord.Attachment(reference: "photo", contentType: "image/jpeg")
        let voice = MessageRecord.Attachment(reference: "voice", contentType: "audio/mp4")
        #expect(ContentKind(incoming("Hello")) == .text)
        #expect(ContentKind(incoming("", attachments: [photo, voice])) == .photo)
        #expect(ContentKind(incoming("A caption", attachments: [voice])) == .voice(nil))
        let media = TestMedia(descriptors: ["voice": try descriptor(.voiceNote, duration: .seconds(3))])
        #expect(ContentKind(incoming("", attachments: [voice]), media: media) == .voice(.seconds(3)))
        #expect(ContentKind(incoming("", attachments: [photo], isDeleted: true)) == .deleted)
    }
}
