import Foundation
import NamusKitContacts
import NamusKitIdentity
import NamusKitUI
import Testing
@testable import NamusKitContactsUI

@Suite("A person as the screens show them")
struct PersonSummaryTests {
    @Test("A contact shows by the name they gave, as a contact, with their fingerprint as the colour seed")
    func contactByOwnName() {
        let person = PersonSummary(makeContact(Cast.ada, name: "Ada Lovelace"))
        #expect(person.id == Cast.ada.id)
        #expect(person.name == "Ada Lovelace")
        #expect(person.profileName == nil)
        #expect(person.relationship == .contact)
        #expect(person.colorSeed == Cast.ada.id.hexEncodedString())
        #expect(person.verifications.isEmpty)
        #expect(person.presence == .hidden)
        #expect(person.notice == nil)
        #expect(person.isBlocked == false)
    }

    @Test("A nickname shows in place of their own name, which stays beside it")
    func nicknameFirst() {
        let person = PersonSummary(makeContact(Cast.ada, name: "Ada Lovelace", nickname: "Aunt Ada"))
        #expect(person.name == "Aunt Ada")
        #expect(person.profileName == "Ada Lovelace")
    }

    @Test("A nickname the same as their own name doesn't show it twice")
    func nicknameSameAsName() {
        let person = PersonSummary(makeContact(Cast.ada, name: "Ada", nickname: "Ada"))
        #expect(person.name == "Ada")
        #expect(person.profileName == nil)
    }

    @Test("A contact with no name shows the first sixteen digits of their fingerprint")
    func namelessContact() {
        let person = PersonSummary(makeContact(Cast.ada))
        #expect(person.name == Cast.ada.id.formatted(.short))
        #expect(person.profileName == nil)
    }

    @Test("A verified contact carries the safety number mark; an unverified one carries none")
    func verification() {
        #expect(PersonSummary(makeContact(Cast.ada, isVerified: true)).verifications.map(\.id) == ["safety-number"])
        #expect(PersonSummary(makeContact(Cast.ada, isVerified: false)).verifications.isEmpty)
    }

    @Test("The colour seed stays when the name changes")
    func colourSeedFollowsKeys() {
        let before = PersonSummary(makeContact(Cast.ada, name: "Ada"))
        let after = PersonSummary(makeContact(Cast.ada, name: "Ada L.", nickname: "A"))
        #expect(before.colorSeed == after.colorSeed)
        #expect(before.colorSeed != PersonSummary(makeContact(Cast.bob, name: "Ada")).colorSeed)
    }

    @Test("A picture, presence, block and notice given to an adapter carry through")
    func extrasCarryThrough() {
        let notice = SafetyNotice(reason: .keysChanged, contactID: Cast.ada.id, contactName: "Ada")
        let image = ImageReference(id: "avatar-ada")
        let person = PersonSummary(
            makeContact(Cast.ada, name: "Ada"),
            isBlocked: true,
            image: image,
            presence: .online,
            notice: notice
        )
        #expect(person.image == image)
        #expect(person.presence == .online)
        #expect(person.isBlocked)
        #expect(person.notice == notice)
    }

    @Test("A request shows its sender by their fingerprint, with the name they gave apart, never verified")
    func requests() {
        let received = ContactRequest(
            direction: .incoming,
            publicIdentity: Cast.bob.publicIdentity,
            profile: Profile(name: "Bob"),
            date: testStartDate
        )
        let sent = ContactRequest(direction: .outgoing, publicIdentity: Cast.cleo.publicIdentity, date: testStartDate)
        let bob = PersonSummary(received)
        let cleo = PersonSummary(sent)
        #expect(bob.name == Cast.bob.id.formatted(.short))
        #expect(bob.claimedName == "Bob")
        #expect(bob.profileName == nil)
        #expect(bob.relationship == .requestReceived)
        #expect(bob.verifications.isEmpty)
        #expect(cleo.relationship == .requestSent)
        #expect(cleo.name == Cast.cleo.id.formatted(.short))
        #expect(cleo.claimedName == nil)
    }

    @Test("Someone known by their identity is a stranger by default, named by their fingerprint, their name apart")
    func publicIdentity() {
        let named = PersonSummary(Cast.dev.publicIdentity, profile: Profile(name: "Dev"))
        #expect(named.relationship == .stranger)
        #expect(named.name == Cast.dev.id.formatted(.short))
        #expect(named.claimedName == "Dev")
        #expect(named.id == Cast.dev.id)
        #expect(PersonSummary(Cast.dev.publicIdentity).name == Cast.dev.id.formatted(.short))
        #expect(PersonSummary(Cast.dev.publicIdentity).claimedName == nil)
    }

    /// The rule NamusKitContacts' PersonName gives every kit: whoever isn't a contact can't take a contact's name.
    @Test("A stranger who gives a contact's name shows by their fingerprint, never by that name")
    func strangerWithAContactsName() {
        let mum = PersonSummary(makeContact(Cast.ada, nickname: "Mum"))
        let request = ContactRequest(
            direction: .incoming,
            publicIdentity: Cast.eve.publicIdentity,
            profile: Profile(name: "Mum"),
            date: testStartDate
        )

        let stranger = PersonSummary(request)

        #expect(mum.name == "Mum")
        #expect(mum.claimedName == nil)
        #expect(stranger.name == Cast.eve.id.formatted(.short))
        #expect(stranger.claimedName == "Mum")
    }

    @Test("A summary made from its parts takes the fingerprint's digits as its colour seed unless given one")
    func memberwise() {
        let plain = PersonSummary(id: Cast.ada.id, name: "Ada", relationship: .contact)
        #expect(plain.colorSeed == Cast.ada.id.hexEncodedString())
        let seeded = PersonSummary(id: Cast.ada.id, name: "Ada", relationship: .contact, colorSeed: "seed")
        #expect(seeded.colorSeed == "seed")
    }

    @Test("A blocked stranger shows by their fingerprint")
    func blockedStranger() {
        let person = PersonSummary(stranger: Cast.eve.id, isBlocked: true, image: nil, presence: .hidden)
        #expect(person.name == Cast.eve.id.formatted(.short))
        #expect(person.relationship == .stranger)
        #expect(person.isBlocked)
    }

    @Test("The safety number mark is a custom kind of its own, with a symbol")
    func safetyNumberKind() {
        guard case .custom(let id, _, let systemImage) = VerificationKind.safetyNumber else {
            Issue.record("The safety number mark isn't a custom kind")
            return
        }
        #expect(id == "safety-number")
        #expect(systemImage == "checkmark.seal.fill")
        #expect(VerificationKind.safetyNumber.id != VerificationKind.identity.id)
    }
}
