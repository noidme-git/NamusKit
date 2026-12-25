import Foundation
import NamusKitNostr
import Testing

/// The labels an event carries about itself (NIP-32), its content warning (NIP-36), and the tags that write them.
struct SelfLabelTests {
    @Test func theTagHelpersWriteNIP32sAndNIP36sShapes() {
        #expect(Event.Tag.labelNamespace("listing").fields == ["L", "listing"])
        #expect(Event.Tag.label(.init(namespace: "listing", value: "negotiable")).fields
            == ["l", "negotiable", "listing"])
        #expect(Event.Tag.contentWarning().fields == ["content-warning"])
        #expect(Event.Tag.contentWarning("Spoilers").fields == ["content-warning", "Spoilers"])
        #expect(Event.Tag.contentWarning("").fields == ["content-warning"])
    }

    @Test func anEventsLabelsAboutItselfReadBack() throws {
        let tags: [Event.Tag] = [
            .labelNamespace("listing"),
            .label(.init(namespace: "listing", value: "negotiable")),
            .label(.init(namespace: "elsewhere", value: "dropped")),
            Event.Tag("t", ["bikes"])
        ]
        let unsigned = UnsignedEvent(author: alice.publicKey, kind: .classifiedListing, tags: tags, createdAt: fixedNow)
        let event = try unsigned.signed(with: alice)

        #expect(unsigned.selfLabels == [.init(namespace: "listing", value: "negotiable")])
        #expect(event.selfLabels == unsigned.selfLabels)
    }

    @Test func anEventWithNoLabelsHasNone() throws {
        #expect(try makeEvent(tags: [Event.Tag("t", ["bikes"])]).selfLabels.isEmpty)
    }

    @Test func aContentWarningReadsWithItsReason() throws {
        let event = try makeEvent(tags: [.contentWarning("Spoilers")])

        #expect(event.contentWarning == ContentWarningTag(reason: "Spoilers"))
        #expect(event.unsignedEvent.contentWarning == ContentWarningTag(reason: "Spoilers"))
    }

    @Test(arguments: [["content-warning"], ["content-warning", ""]])
    func aContentWarningWithoutAReasonReadsWithNone(fields: [String]) throws {
        let event = try makeEvent(tags: [try Event.Tag(fields: fields)])

        #expect(event.contentWarning == ContentWarningTag())
        #expect(event.contentWarning?.reason == nil)
    }

    @Test func anEventWithNoContentWarningHasNone() throws {
        #expect(try makeEvent().contentWarning == nil)
    }
}
