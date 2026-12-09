import Foundation
import NamusKitCalls
import NamusKitCallsUI
import NamusKitContacts
import NamusKitIdentity
import NamusKitTesting
import NamusKitUI
import Testing

@Suite("A directory of contacts")
struct ContactParticipantDirectoryTests {
    let samContact = Contact(
        publicIdentity: Identity(testSeed: "zebra-sam").publicIdentity,
        profile: Profile(name: "Zebra Sam"),
        dateAdded: testStartDate
    )
    let anaContact = Contact(
        publicIdentity: Identity(testSeed: "zebra-ana").publicIdentity,
        profile: Profile(name: "Zebra Ana"),
        nickname: "Zebra Annie",
        dateAdded: testStartDate
    )

    /// Each contact's handle: an opaque value made from their fingerprint, as an app's would be.
    func callHandle(of contact: Contact) -> CallHandle? {
        CallHandle("handle-\(contact.id.hexEncodedString().prefix(8))")
    }

    @Test("A contact shows by their contact name, coloured by their fingerprint")
    func contact() throws {
        let directory = ContactParticipantDirectory(contacts: [samContact], handle: callHandle(of:))
        let samHandle = try #require(callHandle(of: samContact))
        let summary = try #require(directory.participant(for: samHandle))
        #expect(summary.name == "Zebra Sam")
        #expect(summary.colorSeed == samContact.id.hexEncodedString())
        #expect(summary.image == nil)
    }

    @Test("A nickname shows ahead of the name the contact gave")
    func nickname() throws {
        let directory = ContactParticipantDirectory(contacts: [anaContact], handle: callHandle(of:))
        #expect(directory.participant(for: try #require(callHandle(of: anaContact)))?.name == "Zebra Annie")
    }

    @Test("Pictures come from the app")
    func pictures() throws {
        let directory = ContactParticipantDirectory(
            contacts: [samContact],
            image: { ImageReference(id: "photo-\($0.id.hexEncodedString().prefix(4))") },
            handle: callHandle(of:)
        )
        let summary = directory.participant(for: try #require(callHandle(of: samContact)))
        #expect(summary?.image?.id.hasPrefix("photo-") == true)
    }

    @Test("Someone who isn't a contact, or a contact with no handle, isn't in the directory")
    func notContacts() throws {
        let directory = ContactParticipantDirectory(contacts: [samContact, anaContact]) { contact in
            contact.id == anaContact.id ? nil : callHandle(of: contact)
        }
        #expect(directory.participant(for: try #require(callHandle(of: samContact))) != nil)
        #expect(directory.participant(for: try #require(callHandle(of: anaContact))) == nil)
        #expect(directory.participant(for: stranger) == nil)
    }

    @Test("When two contacts give one handle, the first keeps it")
    func sharedHandle() {
        let directory = ContactParticipantDirectory(contacts: [anaContact, samContact]) { _ in sam }
        #expect(directory.participant(for: sam)?.name == "Zebra Annie")
    }
}
