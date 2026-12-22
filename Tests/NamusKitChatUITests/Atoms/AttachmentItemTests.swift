import NamusKitChatUI
import NamusKitMedia
import NamusKitUI
import Testing

/// An attachment shows as its kind, its picture, shape and waveform, from the attachment and its media's description.
struct AttachmentItemTests {
    @Test("A photo alone shows by its reference, with no shape until a description gives one")
    func photoAlone() {
        let file = MessageRecord.Attachment(
            reference: "p1",
            contentType: "image/jpeg",
            byteCount: 2_048,
            name: "beach.jpg"
        )
        let item = AttachmentItem(file)
        #expect(item.id == "p1")
        #expect(item.kind == .photo)
        #expect(item.image == ImageReference(id: "p1"))
        #expect(item.aspectRatio == nil)
        #expect(item.placeholder == nil)
        #expect(item.waveform.isEmpty)
        #expect(item.byteCount == 2_048)
        #expect(item.fileName == "beach.jpg")
    }

    @Test("A photo's description gives its shape")
    func photoShape() throws {
        let item = AttachmentItem(
            MessageRecord.Attachment(reference: "p1", contentType: "image/heic"),
            descriptor: try descriptor(.photo, pixelSize: PixelSize(width: 1_200, height: 1_600))
        )
        #expect(item.aspectRatio == 0.75)
    }

    @Test("A video shows its first frame by its reference, with its length")
    func video() throws {
        let item = AttachmentItem(
            MessageRecord.Attachment(reference: "v1", contentType: "video/mp4"),
            descriptor: try descriptor(
                .video,
                pixelSize: PixelSize(width: 1_920, height: 1_080),
                duration: .seconds(62)
            )
        )
        #expect(item.kind == .video(.seconds(62)))
        #expect(item.image == ImageReference(id: "v1"))
        #expect(item.aspectRatio == 1_920.0 / 1_080.0)
    }

    @Test("A voice note shows its waveform and length, and no picture")
    func voiceNote() throws {
        let levels: [Float] = [0, 0.5, 1]
        let item = AttachmentItem(
            MessageRecord.Attachment(reference: "a1", contentType: "audio/mp4"),
            descriptor: try descriptor(.voiceNote, duration: .seconds(42), levels: levels)
        )
        #expect(item.kind == .voice(.seconds(42)))
        #expect(item.image == nil)
        #expect(item.aspectRatio == nil)
        #expect(item.waveform.count == 3)
        #expect(item.waveform.first == 0)
        #expect(item.waveform.last == 1)
    }

    @Test("A document shows no picture, even with a description that gives a shape")
    func document() throws {
        let item = AttachmentItem(
            MessageRecord.Attachment(reference: "d1", contentType: "application/pdf"),
            descriptor: try descriptor(MediaKind(rawValue: 150), pixelSize: PixelSize(width: 10, height: 10))
        )
        #expect(item.kind == .document)
        #expect(item.image == nil)
        #expect(item.aspectRatio == nil)
    }

    @Test("The attachment's size comes first, then what the description says was sent")
    func byteCount() throws {
        let described = try descriptor(.photo, byteCount: 9_999)
        let sized = MessageRecord.Attachment(reference: "p", contentType: "image/png", byteCount: 10)
        let unsized = MessageRecord.Attachment(reference: "p", contentType: "image/png")
        #expect(AttachmentItem(sized, descriptor: described).byteCount == 10)
        #expect(AttachmentItem(unsized, descriptor: described).byteCount == 9_999)
        #expect(AttachmentItem(MessageRecord.Attachment(reference: "p", contentType: "image/png")).byteCount == nil)
    }
}

/// A sender's description can't make a file that isn't a picture reach the image loader as one.
struct AttachmentItemTrustTests {
    @Test("A photo's description on a drawing or a document gives no picture", arguments: [
        "image/svg+xml", "application/pdf", "text/html"
    ])
    func photoDescriptionOnOtherFiles(contentType: String) throws {
        let item = AttachmentItem(
            MessageRecord.Attachment(reference: "f1", contentType: contentType),
            descriptor: try descriptor(.photo, pixelSize: PixelSize(width: 10, height: 10))
        )
        #expect(item.kind == .document)
        #expect(item.image == nil)
        #expect(item.aspectRatio == nil)
    }
}
