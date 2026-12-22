import Foundation
import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

@Suite("How a call shows its people")
struct ParticipantDirectoryTests {
    let directory = TestDirectory()

    @Test("Someone the directory knows shows as it says, whatever name their call carries")
    func known() {
        let summary = directory.summary(of: sam, claimedName: "Someone Else")
        #expect(summary == ParticipantSummary(name: "Zebra Sam", colorSeed: "seed-zebra-sam"))
        #expect(summary.isKnown)
        #expect(summary.claimedName == nil)
    }

    @Test("A stranger who calls themselves a contact's name doesn't pass for the contact")
    func strangerClaimsAContactsName() {
        let contact = directory.summary(of: sam, claimedName: nil)
        let impostor = directory.summary(of: stranger, claimedName: "Zebra Sam")
        #expect(impostor.name != contact.name)
        #expect(impostor.name == Words.unknownName)
        #expect(impostor.isKnown == false)
        #expect(impostor.claimedName == "Zebra Sam")
        #expect(impostor != contact)
    }

    @Test("Someone unknown keeps the name their call carries apart, cleaned as a contact's name is")
    func claimedName() {
        let summary = directory.summary(of: stranger, claimedName: "  Ada \u{202E}Lovelace ")
        #expect(summary.name == Words.unknownName)
        #expect(summary.claimedName == "Ada Lovelace")
        #expect(summary.isKnown == false)
        #expect(summary.colorSeed == stranger.value)
        #expect(summary.image == nil)
    }

    @Test("Someone unknown with no name shows as Unknown, never by a generic handle")
    func unknown() {
        for claimed in [nil, "   ", "\u{200B}"] {
            let summary = directory.summary(of: stranger, claimedName: claimed)
            #expect(summary.name == Words.unknownName)
            #expect(summary.claimedName == nil)
        }
    }

    @Test("A phone number or email address handle shows as it is, cleaned, with any name apart")
    func readableHandles() {
        let phone = CallHandle(" +44 20 7946 0000\u{202E} ", kind: .phoneNumber)
        #expect(directory.summary(of: phone, claimedName: nil).name == "+44 20 7946 0000")
        let email = CallHandle("zebra@example.com", kind: .emailAddress)
        #expect(directory.summary(of: email, claimedName: nil).name == "zebra@example.com")
        let named = directory.summary(of: email, claimedName: "Zebra Mail")
        #expect(named.name == "zebra@example.com")
        #expect(named.claimedName == "Zebra Mail")
    }

    @Test("Someone the directory names without knowing them keeps the name their call carries apart, cleaned")
    func namedButNotKnown() {
        let summary = KeysDirectory().summary(of: stranger, claimedName: "  Zebra \u{202E}Sam ")
        #expect(summary.name == "3F2A 91C0 4D7E 08B1")
        #expect(summary.isKnown == false)
        #expect(summary.claimedName == "Zebra Sam")
        #expect(KeysDirectory().summary(of: stranger, claimedName: nil).claimedName == nil)
    }

    @Test("A summary the app makes is known, and never carries a claimed name")
    func knownSummaries() {
        #expect(ParticipantSummary(name: "Zebra", colorSeed: "seed").isKnown)
        #expect(ParticipantSummary(name: "Zebra", colorSeed: "seed", claimedName: "Other").claimedName == nil)
        let preview = ParticipantSummary(name: "Unknown", colorSeed: "seed", isKnown: false, claimedName: "Zebra")
        #expect(preview.claimedName == "Zebra")
    }
}

/// A directory that names everyone by the start of a key's fingerprint, knowing none of them, as an app does for
/// someone who isn't a contact.
private struct KeysDirectory: ParticipantDirectory {
    func participant(for handle: CallHandle) -> ParticipantSummary? {
        ParticipantSummary(name: "3F2A 91C0 4D7E 08B1", colorSeed: "seed-\(handle.value)", isKnown: false)
    }
}
