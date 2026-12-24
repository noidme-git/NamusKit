import Foundation
import NamusKitContacts
import NamusKitCore
import NamusKitIdentity
import NamusKitModeration
import NamusKitTesting
import NamusKitUI
import Testing
@testable import NamusKitContactsUI

@MainActor
@Suite("A person's profile", .timeLimit(.minutes(1)))
struct ContactProfileModelTests {
    let world = World()

    /// The started profile of Ada, a contact.
    func adasProfile(
        nickname: String? = nil,
        isVerified: Bool = false,
        policy: ContactProfilePolicy = ContactProfilePolicy(),
        hasNewKeys: Bool = false
    ) async throws -> ContactProfileModel {
        try await world.addContact(Cast.ada, name: "Ada", nickname: nickname, isVerified: isVerified)
        let profile = world.profile(of: Cast.ada, policy: policy, hasNewKeys: hasNewKeys)
        await profile.start()
        return profile
    }

    // MARK: Showing

    @Test("A contact's profile shows them, when they were added, and the safety number with them")
    func contact() async throws {
        let profile = try await adasProfile(nickname: "Aunt Ada")
        let person = try #require(profile.person)
        #expect(profile.hasLoaded)
        #expect(person.name == "Aunt Ada")
        #expect(person.profileName == "Ada")
        #expect(person.relationship == .contact)
        #expect(profile.isContact)
        #expect(profile.nickname == "Aunt Ada")
        #expect(profile.dateAdded == testStartDate)
        #expect(profile.safetyNumber == SafetyNumber(between: Cast.person.publicIdentity, and: Cast.ada.publicIdentity))
        #expect(profile.isBlocked == false)
        #expect(profile.isMuted == false)
    }

    @Test("Someone the store knows nothing of has no person and no safety number")
    func unknown() async {
        let profile = world.profile(of: Cast.eve)
        await profile.start()
        #expect(profile.hasLoaded)
        #expect(profile.person == nil)
        #expect(profile.safetyNumber == nil)
        #expect(profile.isContact == false)
    }

    @Test("Someone who sent a request shows as such, with their safety number and a notice for a contact's name")
    func request() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        try await world.receiveRequest(from: Cast.eve, name: "Ada")
        let profile = world.profile(of: Cast.eve)
        await profile.start()

        let person = try #require(profile.person)
        #expect(person.relationship == .requestReceived)
        #expect(person.notice?.reason == .looksLikeContact)
        #expect(person.notice?.contactID == Cast.ada.id)
        #expect(profile.safetyNumber == SafetyNumber(between: Cast.person.publicIdentity, and: Cast.eve.publicIdentity))
        #expect(profile.nickname == nil)
        #expect(profile.dateAdded == nil)
    }

    @Test("A blocked stranger shows by their fingerprint, blocked")
    func blockedStranger() async throws {
        try await world.block(Cast.eve)
        let profile = world.profile(of: Cast.eve)
        await profile.start()
        #expect(profile.isBlocked)
        #expect(profile.person?.name == Cast.eve.id.formatted(.short))
        #expect(profile.person?.isBlocked == true)
    }

    @Test("A change made elsewhere shows at once")
    func liveChanges() async throws {
        let profile = try await adasProfile()
        try await world.store.update(Cast.ada.id) { $0.isVerified = true }
        #expect(await eventually { profile.isVerified })
        #expect(profile.person?.verifications.map(\.id) == ["safety-number"])
    }

    @Test("Presence shows on the person")
    func presence() async throws {
        let profile = try await adasProfile()
        profile.setPresence(.lastSeen(testStartDate))
        #expect(profile.person?.presence == .lastSeen(testStartDate))
    }

    @Test("A store that can't be read leaves the profile unloaded, with the reason")
    func loadFailure() async {
        world.files.fail([.load], with: TestFailure())
        let profile = world.profile(of: Cast.ada)
        await profile.start()
        #expect(profile.hasLoaded == false)
        #expect(profile.loadError == .storageFailed)
    }

    // MARK: Verifying

    @Test("Marking verified shows the mark; marking unverified takes it away")
    func verify() async throws {
        let profile = try await adasProfile()
        try await profile.markVerified()
        #expect(profile.isVerified)
        #expect(profile.person?.verifications.map(\.id) == ["safety-number"])
        try await profile.markUnverified()
        #expect(profile.isVerified == false)
        #expect(profile.person?.verifications.isEmpty == true)
    }

    @Test("Only a contact can be verified")
    func verifyNonContact() async {
        let profile = world.profile(of: Cast.eve)
        await profile.start()
        await #expect(throws: ContactsUIError.notFound) { try await profile.markVerified() }
    }

    @Test("New keys warn until the person verifies them")
    func newKeys() async throws {
        let profile = try await adasProfile(hasNewKeys: true)
        let notice = try #require(profile.person?.notice)
        #expect(notice.reason == .keysChanged)
        #expect(notice.contactID == Cast.ada.id)
        #expect(notice.contactName == "Ada")

        try await profile.markVerified()
        #expect(profile.person?.notice == nil)
        try await profile.markUnverified()
        #expect(profile.person?.notice?.reason == .keysChanged)
    }

    @Test("New keys the app learns while the profile shows warn once it reloads; a verified contact isn't warned about")
    func newKeysLater() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        let newKeys = Shared(false)
        let profile = ContactProfileModel(
            id: Cast.ada.id,
            ownIdentity: Cast.person.publicIdentity,
            contacts: world.store,
            blocks: world.blocks,
            delivery: world.delivery,
            clock: world.clock,
            now: world.now,
            hasNewKeys: { _ in newKeys.value }
        )
        await profile.start()
        #expect(profile.person?.notice == nil)
        newKeys.value = true
        profile.reloadPerson()
        #expect(profile.person?.notice?.reason == .keysChanged)

        let verified = try await adasProfile(isVerified: true, hasNewKeys: true)
        #expect(verified.person?.notice == nil)
    }

    // MARK: Naming

    @Test("A nickname shows in place of their name; nil or nothing visible takes it away")
    func nickname() async throws {
        let profile = try await adasProfile()
        try await profile.setNickname("Mum")
        #expect(profile.nickname == "Mum")
        #expect(profile.person?.name == "Mum")
        #expect(profile.person?.profileName == "Ada")

        try await profile.setNickname("  \u{200B} ")
        #expect(profile.nickname == nil)
        #expect(profile.person?.name == "Ada")

        try await profile.setNickname("Mum")
        try await profile.setNickname(nil)
        #expect(profile.nickname == nil)
    }

    // MARK: Blocking and removing

    @Test("Blocking and unblocking change the app's block list and show at once; a blocked contact stays a contact")
    func block() async throws {
        let profile = try await adasProfile()
        try await profile.block()
        #expect(profile.isBlocked)
        #expect(profile.isContact)
        #expect(profile.person?.isBlocked == true)
        #expect(world.blocks.isBlocked(PersonID(Cast.ada.id)))
        await profile.unblock()
        #expect(profile.isBlocked == false)
        #expect(profile.person?.isBlocked == false)
        #expect(world.blocks.isBlocked(PersonID(Cast.ada.id)) == false)
    }

    @Test("Blocking someone who sent a request ends it; the profile shows them as a blocked stranger")
    func blockRequest() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let profile = world.profile(of: Cast.cleo)
        await profile.start()
        try await profile.block()
        #expect(profile.person?.relationship == .stranger)
        #expect(profile.person?.isBlocked == true)
        #expect(try await world.store.snapshot().requests.isEmpty)
    }

    @Test("The person can't block themselves, and a full block list refuses another")
    func blockRefused() async throws {
        let world = World(blockLimits: BlockList.Limits(maximumItems: 1))
        await #expect(throws: ContactsUIError.ownIdentity) { try await world.profile(of: Cast.person).block() }
        try await world.blocks.block(.topic("spoilers"))
        let profile = world.profile(of: Cast.ada)
        await profile.start()
        await #expect(throws: ContactsUIError.blockListFull) { try await profile.block() }
        #expect(profile.isBlocked == false)
    }

    @Test("A block or an unblock made elsewhere in the app shows at once, and ends a request with them")
    func liveBlocks() async throws {
        try await world.receiveRequest(from: Cast.cleo, name: "Cleo")
        let profile = world.profile(of: Cast.cleo)
        await profile.start()
        #expect(profile.person?.relationship == .requestReceived)

        try await world.block(Cast.cleo)
        #expect(await eventually { profile.isBlocked && profile.person?.relationship == .stranger })
        #expect(profile.person?.isBlocked == true)
        #expect(try await world.store.snapshot().requests.isEmpty)

        await world.blocks.unblock(.person(PersonID(Cast.cleo.id)))
        #expect(await eventually { profile.isBlocked == false })
        #expect(profile.person == nil)
    }

    @Test("Removing a contact leaves nobody to show; removing someone who isn't one is refused")
    func remove() async throws {
        let profile = try await adasProfile()
        try await profile.remove()
        #expect(profile.isContact == false)
        #expect(profile.person == nil)
        await #expect(throws: ContactsUIError.notFound) { try await profile.remove() }
    }

    @Test("Removing works before the profile reads anything, and refuses someone who isn't a contact")
    func removeBeforeStart() async throws {
        try await world.addContact(Cast.ada, name: "Ada")
        try await world.profile(of: Cast.ada).remove()
        #expect(try await world.store.load(Cast.ada.id) == nil)
        await #expect(throws: ContactsUIError.notFound) { try await world.profile(of: Cast.eve).remove() }
    }

    @Test("A store that can't save keeps the contact as it was")
    func unsaved() async throws {
        let profile = try await adasProfile()
        world.files.fail([.save], with: TestFailure())
        await #expect(throws: ContactsUIError.storageFailed) { try await profile.markVerified() }
        #expect(profile.isVerified == false)
    }

    // MARK: Sharing

    @Test("A verified contact shares as their identity and own profile, without the nickname")
    func share() async throws {
        let profile = try await adasProfile(nickname: "Aunt Ada", isVerified: true)
        #expect(profile.canShare)
        let card = try profile.share()
        #expect(card.publicIdentity == Cast.ada.publicIdentity)
        #expect(card.profile.name == "Ada")
    }

    @Test("An unverified contact isn't shared, unless the app shares them")
    func shareUnverified() async throws {
        let profile = try await adasProfile()
        #expect(profile.canShare == false)
        #expect(throws: ContactsUIError.notShareable) { try profile.share() }

        profile.policy.sharesUnverifiedContacts = true
        #expect(profile.canShare)
        #expect(try profile.share().id == Cast.ada.id)
    }

    @Test("Someone who isn't a contact can't be shared")
    func shareNonContact() async {
        let profile = world.profile(of: Cast.eve, policy: ContactProfilePolicy(sharesUnverifiedContacts: true))
        await profile.start()
        #expect(profile.canShare == false)
        #expect(throws: ContactsUIError.notFound) { try profile.share() }
    }
}
