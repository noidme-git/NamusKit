import Foundation
import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

@Suite("How a call shows its people")
struct ParticipantDirectoryTests {
    let directory = TestDirectory()

    @Test("Someone the directory knows shows as it says, whatever name their call carries")
    func known() {
        let summary = directory.summary(of: sam, displayName: "Someone Else")
        #expect(summary == ParticipantSummary(name: "Zebra Sam", colorSeed: "seed-zebra-sam"))
    }

    @Test("Someone unknown shows by the name their call carries, cleaned as a contact's name is")
    func carriedName() {
        let summary = directory.summary(of: stranger, displayName: "  Ada \u{202E}Lovelace ")
        #expect(summary.name == "Ada Lovelace")
        #expect(summary.colorSeed == stranger.value)
        #expect(summary.image == nil)
    }

    @Test("Someone unknown with no name shows as Unknown, never by a generic handle")
    func unknown() {
        #expect(directory.summary(of: stranger, displayName: nil).name == Words.unknownName)
        #expect(directory.summary(of: stranger, displayName: "   ").name == Words.unknownName)
        #expect(directory.summary(of: stranger, displayName: "\u{200B}").name == Words.unknownName)
    }

    @Test("A phone number or email address handle shows as it is, cleaned, when the call carries no name")
    func readableHandles() {
        let phone = CallHandle(" +44 20 7946 0000\u{202E} ", kind: .phoneNumber)
        #expect(directory.summary(of: phone, displayName: nil).name == "+44 20 7946 0000")
        let email = CallHandle("zebra@example.com", kind: .emailAddress)
        #expect(directory.summary(of: email, displayName: nil).name == "zebra@example.com")
        #expect(directory.summary(of: email, displayName: "Zebra Mail").name == "Zebra Mail")
    }
}
