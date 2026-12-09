import Foundation
import NamusKitContacts
import Testing
@testable import NamusKitContactsUI

@Suite("Where an invite stands")
struct InviteLinkStateTests {
    let format = InviteLinkFormat(scheme: "https", host: "example.com", path: "/invite")

    func link(expiringIn seconds: TimeInterval) throws -> InviteLink {
        InviteLink(try Invite(signedBy: Cast.person, expirationDate: testStartDate + seconds), format: format)
    }

    @Test("No invite: nothing to share, no time left, and nothing to expire")
    func notMade() {
        let state = InviteLinkState.notMade
        #expect(state.link == nil)
        #expect(state.isReady == false)
        #expect(state.timeRemaining(at: testStartDate) == .zero)
        #expect(state.updated(at: testStartDate + 1_000) == .notMade)
    }

    @Test("A ready invite has the time until its expiration date left, and expires on it")
    func ready() throws {
        let link = try link(expiringIn: 60)
        let state = InviteLinkState.ready(link)
        #expect(state.link == link)
        #expect(state.isReady)
        #expect(state.timeRemaining(at: testStartDate) == .seconds(60))
        #expect(state.timeRemaining(at: testStartDate + 45) == .seconds(15))
        #expect(state.updated(at: testStartDate + 59) == state)
        #expect(state.updated(at: testStartDate + 60) == .expired(link))
        #expect(state.updated(at: testStartDate + 600) == .expired(link))
    }

    @Test("An expired invite keeps its link, has no time left, and stays expired")
    func expired() throws {
        let link = try link(expiringIn: 60)
        let state = InviteLinkState.expired(link)
        #expect(state.link == link)
        #expect(state.isReady == false)
        #expect(state.timeRemaining(at: testStartDate) == .zero)
        #expect(state.updated(at: testStartDate) == state)
    }

    @Test("Time left never goes below zero")
    func neverNegative() throws {
        let state = InviteLinkState.ready(try link(expiringIn: 60))
        #expect(state.timeRemaining(at: testStartDate + 3_600) == .zero)
    }
}

@Suite("The apps' choices")
struct PolicyTests {
    @Test("Invites last seven days as links and five minutes as codes, and a shown code's requests wait")
    func inviteDefaults() {
        let policy = InvitePolicy()
        #expect(policy.linkLifetime == .seconds(7 * 24 * 60 * 60))
        #expect(policy.codeLifetime == .seconds(5 * 60))
        #expect(policy.acceptsRequestsFromShownCode == false)
    }

    @Test("A lifetime shorter than a second counts as a second, given or set", arguments: [
        Duration.zero, .milliseconds(500), .seconds(-10)
    ])
    func shortLifetimes(_ lifetime: Duration) {
        var policy = InvitePolicy(linkLifetime: lifetime, codeLifetime: lifetime)
        #expect(policy.linkLifetime == .seconds(1))
        #expect(policy.codeLifetime == .seconds(1))
        policy.linkLifetime = .seconds(30)
        policy.linkLifetime = lifetime
        policy.codeLifetime = lifetime
        #expect(policy.linkLifetime == .seconds(1))
        #expect(policy.codeLifetime == .seconds(1))
    }

    @Test("A list is sorted by name, grouped by initial, without blocked contacts, by default")
    func listDefaults() {
        let policy = ContactListPolicy()
        #expect(policy.sorting == .name)
        #expect(policy.grouping == .initial)
        #expect(policy.showsBlockedContacts == false)
        #expect(policy.locale == .autoupdatingCurrent)
    }

    @Test("A profile shares only verified contacts by default")
    func profileDefaults() {
        #expect(ContactProfilePolicy().sharesUnverifiedContacts == false)
        #expect(ContactProfilePolicy(sharesUnverifiedContacts: true).sharesUnverifiedContacts)
    }
}
