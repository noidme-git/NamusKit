import Foundation
import NamusKitContacts
import NamusKitUI
import Testing
@testable import NamusKitContactsUI

@Suite("What the person is told")
struct PeopleErrorTests {
    @Test("Each of NamusKitContacts' errors says what it means for the person", arguments: [
        (ContactsError.notFound, PeopleError.notFound),
        (.ownIdentity, .ownIdentity),
        (.blocked, .blocked),
        (.blockListFull, .blockListFull),
        (.notAnInviteLink, .notAnInvite),
        (.expired, .inviteExpired),
        (.malformedInvite, .damagedInvite),
        (.authenticationFailed, .damagedInvite),
        (.unsupportedVersion, .unsupportedVersion),
        (.signingFailed, .inviteNotMade),
        (.appDataTooLong, .inviteNotMade),
        (.tooLongForQRCode, .inviteNotMade),
        (.drawingFailed, .inviteNotMade),
        (.malformedStoredData, .storageFailed),
        (.malformedMessage, .storageFailed)
    ])
    func contactsErrors(_ error: ContactsError, _ expected: PeopleError) {
        #expect(PeopleError(error) == expected)
        #expect(PeopleError(error as any Error) == expected)
    }

    @Test("A people error stays as it is")
    func peopleErrorsStay() {
        for error in PeopleError.allCases {
            #expect(PeopleError(error as any Error) == error)
        }
    }

    @Test("Any other error, such as a file store's, is a storage failure")
    func otherErrors() {
        #expect(PeopleError(TestFailure()) == .storageFailed)
        #expect(PeopleError(CocoaError(.fileWriteOutOfSpace)) == .storageFailed)
    }

    @Test("Refusals are what the person can put right; failures are what went wrong")
    func refusals() {
        let failures: Set<PeopleError> = [.inviteNotMade, .deliveryFailed, .storageFailed]
        for error in PeopleError.allCases {
            #expect(error.isRefusal == !failures.contains(error), "\(error)")
        }
    }
}

@Suite("Small values")
struct ValueTests {
    @Test("A card carries the contact's own profile, never the nickname or the verification")
    func card() throws {
        let profile = try Profile(name: "Ada", appData: Data([1, 2, 3]))
        let contact = Contact(
            publicIdentity: Cast.ada.publicIdentity,
            profile: profile,
            nickname: "Aunt Ada",
            isVerified: true,
            dateAdded: testStartDate
        )
        let card = ContactCard(contact)
        #expect(card.publicIdentity == Cast.ada.publicIdentity)
        #expect(card.profile == profile)
        #expect(card.profile.name == "Ada")
        #expect(card.id == Cast.ada.id)
    }

    @Test("An invite link carries its invite in the app's format, which reads it back")
    func inviteLink() throws {
        let format = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")
        let invite = try Invite(signedBy: Cast.ada, expirationDate: testStartDate + 60)
        let link = InviteLink(invite, format: format)
        #expect(link.id == invite.id)
        #expect(link.expirationDate == invite.expirationDate)
        #expect(try format.decode(link.url, at: testStartDate) == invite)
    }

    @Test("A section is identified by its title")
    func section() {
        let section = ContactSection(title: "A", people: [])
        #expect(section.id == "A")
    }

    @Test("A duration converts to seconds, fractions too, and back from dates")
    func durations() {
        #expect(Duration.seconds(90).timeInterval == 90)
        #expect(Duration.milliseconds(1_500).timeInterval == 1.5)
        #expect(Duration.time(until: testStartDate + 30, from: testStartDate) == .seconds(30))
        #expect(Duration.time(until: testStartDate, from: testStartDate + 30) == .seconds(-30))
    }

    @Test("Presence is logged by its kind alone", arguments: [
        (Presence.hidden, "hidden"),
        (.online, "online"),
        (.recentlyActive, "recently active"),
        (.lastSeen(testStartDate), "last seen"),
        (.composing(.text), "composing")
    ])
    func presenceKinds(_ presence: Presence, _ name: String) {
        #expect(presence.kindName == name)
    }
}
