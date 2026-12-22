import NamusKitMessaging
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitChatUI

/// A quote shows who wrote the message quoted, its kind, the start of its words and a thumbnail of a photo or video.
struct QuoteSummaryTests {
    let photo = Message.Attachment(reference: "photo-1", contentType: "image/jpeg")

    @Test("A message's words quote with its author's name and colour")
    func words() {
        let author = AuthorSummary(id: asha.fingerprint, name: "Asha", colorSeed: "seed")
        let quote = QuoteSummary(incoming("See you at 5"), author: author)
        #expect(quote.author == Text(verbatim: "Asha"))
        #expect(quote.colorSeed == "seed")
        #expect(quote.content == .available(kind: .text, excerpt: Text(verbatim: "See you at 5"), thumbnail: nil))
    }

    @Test("A photo quotes as a photo, its caption as the excerpt, and its reference as the thumbnail")
    func photoWithCaption() {
        let quote = QuoteSummary(incoming("Beach", attachments: [photo]), author: asha.author)
        #expect(quote.content == .available(
            kind: .photo,
            excerpt: Text(verbatim: "Beach"),
            thumbnail: ImageReference(id: "photo-1")
        ))
    }

    @Test("A file that isn't a picture has no thumbnail, and no words make no excerpt")
    func documentWithoutWords() {
        let pdf = Message.Attachment(reference: "doc", contentType: "application/pdf")
        let quote = QuoteSummary(incoming("  \n ", attachments: [pdf]), author: asha.author)
        #expect(quote.content == .available(kind: .document, excerpt: nil, thumbnail: nil))
    }

    @Test("A photo's description on a drawing gives no thumbnail")
    func drawingIsNoPicture() throws {
        let drawing = Message.Attachment(reference: "drawing", contentType: "image/svg+xml")
        let media = TestMedia(descriptors: ["drawing": try descriptor(.photo)])
        let quote = QuoteSummary(incoming("", attachments: [drawing]), author: asha.author, media: media)
        #expect(quote.content == .available(kind: .document, excerpt: nil, thumbnail: nil))
    }

    @Test("A deleted message quotes as deleted, with nothing of it")
    func deleted() {
        let quote = QuoteSummary(incoming("", attachments: [photo], isDeleted: true), author: asha.author)
        #expect(quote.content == .available(kind: .deleted, excerpt: nil, thumbnail: nil))
    }

    @Test("The media directory tells a voice note from a song")
    func voiceNote() throws {
        let clip = Message.Attachment(reference: "clip", contentType: "audio/mp4")
        let media = TestMedia(descriptors: ["clip": try descriptor(.voiceNote, duration: .seconds(9))])
        let quote = QuoteSummary(incoming("", attachments: [clip]), author: asha.author, media: media)
        #expect(quote.content == .available(kind: .voice(.seconds(9)), excerpt: nil, thumbnail: nil))
    }

    @Test("An excerpt makes runs of spaces and line breaks one space and trims its ends")
    func excerptCollapsesWhiteSpace() {
        #expect(QuoteSummary.excerpt(of: "  Line one\n\n  line\ttwo  ") == "Line one line two")
        #expect(QuoteSummary.excerpt(of: " \n\t ") == nil)
        #expect(QuoteSummary.excerpt(of: "") == nil)
    }

    @Test("A long message's excerpt is cut at a character, never inside one, with an ellipsis")
    func excerptCutsLongText() throws {
        let long = String(repeating: "👩‍👩‍👧‍👦", count: 300)
        let excerpt = try #require(QuoteSummary.excerpt(of: long))
        #expect(excerpt.count == QuoteSummary.maximumExcerptLength + 1)
        #expect(excerpt.hasSuffix("…"))
        #expect(excerpt.dropLast().allSatisfy { $0 == "👩‍👩‍👧‍👦" })
    }

    @Test("A cut that ends on a space drops it before the ellipsis")
    func excerptDropsTrailingSpace() throws {
        let text = String(repeating: "a", count: QuoteSummary.maximumExcerptLength - 1) + " tail of the message"
        let excerpt = try #require(QuoteSummary.excerpt(of: text))
        #expect(excerpt == String(repeating: "a", count: QuoteSummary.maximumExcerptLength - 1) + "…")
    }

    @Test("A message exactly as long as the limit keeps every character")
    func excerptAtTheLimit() {
        let text = String(repeating: "b", count: QuoteSummary.maximumExcerptLength)
        #expect(QuoteSummary.excerpt(of: text) == text)
    }

    @Test("Words in any script quote on one line, trimmed, and nothing but white space quotes nothing",
          arguments: SampleText.edgeCases)
    func sampleText(text: String) {
        let excerpt = QuoteSummary.excerpt(of: text)
        guard let excerpt else {
            #expect(text.allSatisfy { $0.isWhitespace })
            return
        }
        #expect(!excerpt.contains { $0.isNewline })
        #expect(excerpt.first?.isWhitespace == false)
        #expect(excerpt.last?.isWhitespace == false)
        #expect(excerpt.filter { !$0.isWhitespace } == text.filter { !$0.isWhitespace })
    }

    @Test("The quote of a missing message holds nothing of it")
    func unavailable() {
        #expect(QuoteSummary.unavailable.content == .unavailable)
        #expect(QuoteSummary.unavailable.colorSeed.isEmpty)
    }
}
