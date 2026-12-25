import Foundation
import NamusKitChatMessaging
import NamusKitChatUI
import NamusKitChatsUI
import NamusKitContacts
import NamusKitCore
import NamusKitCoreTesting
import NamusKitIdentity
import NamusKitMessaging
import NamusKitModeration
import NamusKitNotifications
import NamusKitUI
import SwiftUI
import Testing

/// The inbox over NamusKitMessaging, NamusKitContacts and a group membership, in memory: rows named by the contacts
/// and by groups' members, kept in step while it runs, with mutes from the app's `MuteList` and blocks from its
/// `BlockList`.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct MessengerInboxTests {
    let membership = MemoryGroupMembership()
    let chats: Chats
    let contacts: ContactStore
    let mutes: MuteList
    /// The app's block list, never started, so it keeps its blocks in memory.
    let blocks: BlockList
    let inbox: MessengerInbox

    init() throws {
        chats = try Chats(groups: membership, filing: .perSubject)
        contacts = ContactStore(identity: Cast.you, files: InMemoryFileStore(), now: chats.now.closure)
        mutes = MuteList(store: InMemoryFileStore(), now: chats.now.closure)
        blocks = BlockList(store: InMemoryBlockListStore(), clock: ManualClock(), now: chats.now.closure)
        inbox = MessengerInbox(
            messenger: chats.messenger,
            store: chats.store,
            contacts: contacts,
            groups: membership,
            you: Cast.you.fingerprint,
            mutes: mutes,
            blocks: blocks,
            files: InMemoryFileStore(),
            subject: { subject, _ in
                subject.rawValue == "item:1" ? ThreadSummary.Subject(Text(verbatim: "Blue bicycle")) : nil
            },
            clock: ManualClock(),
            now: chats.now.closure
        )
    }

    /// Runs the inbox until the test is done with it.
    func running() -> Task<Void, Never> {
        Task { await inbox.run() }
    }

    /// Saves `identity` as a contact named `nickname`.
    func addContact(_ identity: Identity, nickname: String) async throws {
        let contact = Contact(publicIdentity: identity.publicIdentity, nickname: nickname, dateAdded: startDate)
        try await contacts.save(contact)
    }

    /// The row of `id`, as the inbox shows it now.
    func row(_ id: Conversation.ID) -> InboxRow? {
        inbox.model.rows.first { $0.id == ConversationRecord.ID(id) }
    }

    @Test("A conversation about a subject is named by its person, with its subject line from the app")
    func aboutRowNamedByPersonWithSubject() async throws {
        try await addContact(Cast.zebra, nickname: "Zed")
        let about = try await chats.conversation(with: Cast.zebra, about: "item:1")
        let run = running()
        defer { run.cancel() }

        #expect(await eventually { row(about.id) != nil })
        let shown = try #require(row(about.id))
        #expect(shown.summary.title == "Zed")
        #expect(shown.summary.subject == ThreadSummary.Subject(Text(verbatim: "Blue bicycle")))
        #expect(shown.person == Cast.person(Cast.zebra))
        #expect(shown.subject?.rawValue == "item:1")
        #expect(shown.isContact)
    }

    @Test("A group with no title is titled by its other members, from the group membership, as they change")
    func groupTitledByMembers() async throws {
        try await addContact(Cast.zebra, nickname: "Zed")
        try await addContact(Cast.yak, nickname: "Yaz")
        membership.setMembers([Cast.you, Cast.zebra], of: "team")
        try await chats.store.save(Conversation(group: "team"))
        let run = running()
        defer { run.cancel() }

        #expect(await eventually { row(.group("team"))?.summary.title == "Zed" })
        membership.setMembers([Cast.you, Cast.zebra, Cast.yak], of: "team")
        let both = ["Zed", "Yaz"].formatted(.list(type: .and).locale(.autoupdatingCurrent))
        #expect(await eventually { row(.group("team"))?.summary.title == both })
    }

    @Test("A group whose conversation starts while the inbox runs is titled by its members")
    func newGroupTitledByMembers() async throws {
        try await addContact(Cast.zebra, nickname: "Zed")
        membership.setMembers([Cast.you, Cast.zebra], of: "late")
        let run = running()
        defer { run.cancel() }
        #expect(await eventually { inbox.model.hasLoaded })

        try await chats.store.save(Conversation(group: "late"))
        #expect(await eventually { row(.group("late"))?.summary.title == "Zed" })
    }

    @Test("A contact added while the inbox runs names their row")
    func contactsFollowed() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let run = running()
        defer { run.cancel() }
        let stranger = PersonName(stranger: Cast.zebra.fingerprint).name
        #expect(await eventually { row(zebra.id)?.summary.title == stranger })

        try await addContact(Cast.zebra, nickname: "Zed")
        #expect(await eventually { row(zebra.id)?.summary.title == "Zed" })
    }

    @Test("Someone blocked anywhere in the app leaves the inbox at once, and comes back once unblocked")
    func blockedPeopleHiddenByDirectory() async throws {
        try await addContact(Cast.zebra, nickname: "Zed")
        let zebra = try await chats.conversation(with: Cast.zebra)
        let yak = try await chats.conversation(with: Cast.yak)
        let run = running()
        defer { run.cancel() }
        #expect(await eventually { row(zebra.id) != nil && row(yak.id) != nil })

        try await blocks.block(.person(Cast.person(Cast.zebra)))
        try await blocks.block(.person(Cast.person(Cast.yak)))
        #expect(await eventually { row(zebra.id) == nil && row(yak.id) == nil })

        await blocks.unblock(.person(Cast.person(Cast.zebra)))
        #expect(await eventually { row(zebra.id)?.summary.title == "Zed" })
        #expect(row(yak.id) == nil)
    }

    @Test("Someone blocked before the inbox runs is hidden from its first rows")
    func blockedBeforeRunning() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let yak = try await chats.conversation(with: Cast.yak)
        try await blocks.block(.person(Cast.person(Cast.zebra)))
        let run = running()
        defer { run.cancel() }

        #expect(await eventually { inbox.model.hasLoaded })
        #expect(row(zebra.id) == nil)
        #expect(row(yak.id) != nil)
    }

    @Test("A person muted on their profile shows muted when the inbox runs again")
    func muteElsewhereShowsOnTheNextRun() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        var run = running()
        #expect(await eventually { row(zebra.id) != nil })
        #expect(row(zebra.id)?.summary.isMuted == false)
        run.cancel()
        await run.value

        try mutes.mute(Cast.person(Cast.zebra), for: .always)
        run = running()
        defer { run.cancel() }
        #expect(await eventually { row(zebra.id)?.summary.isMuted == true })
    }

    @Test("Muting from the inbox keeps the mute in the app's MuteList, where notifications see it")
    func muteFromTheInbox() async throws {
        let zebra = try await chats.conversation(with: Cast.zebra)
        let run = running()
        defer { run.cancel() }
        #expect(await eventually { row(zebra.id) != nil })

        try await inbox.model.mute(ConversationRecord.ID(zebra.id), for: .eightHours)
        #expect(mutes.isMuted(ConversationRecord.ID(zebra.id).rawValue))
        #expect(await eventually { row(zebra.id)?.summary.isMuted == true })
    }

    /// The inbox is given no offer kind: it reads offers in the one the messenger was made with, so the app's preview
    /// meets a step of an offer as the record's offer.
    @Test("The inbox reads a step of an offer in the messenger's own offer kind")
    func offersInTheMessengersKind() async throws {
        let kind = try #require(Message.Part.Kind(rawValue: "bid"))
        let chats = try Chats(offerKind: kind)
        let inbox = MessengerInbox(
            messenger: chats.messenger,
            store: chats.store,
            contacts: ContactStore(identity: Cast.you, files: InMemoryFileStore(), now: chats.now.closure),
            you: Cast.you.fingerprint,
            mutes: MuteList(store: InMemoryFileStore(), now: chats.now.closure),
            blocks: BlockList(store: InMemoryBlockListStore(), clock: ManualClock(), now: chats.now.closure),
            files: InMemoryFileStore(),
            clock: ManualClock(),
            now: chats.now.closure,
            preview: { message in MessagePreview(excerpt: message.body.offer == nil ? "Words" : "An offer") }
        )
        let chat = try await chats.conversation(with: Cast.zebra)
        let offerID = try #require(Message.Offer.ID(rawValue: "o-1"))
        let offer = try #require(Message.Offer(id: offerID, step: .make, amount: 450, currencyCode: "EUR"))
        let part = offer.part(kind: kind)
        try await chats.receive("Offered €450", in: chat.id, from: Cast.zebra, id: "o", at: 1, part: part)
        let run = Task { await inbox.run() }
        defer { run.cancel() }

        #expect(await eventually { inbox.model.rows.first != nil })
        #expect(inbox.model.rows.first?.summary.lastItem?.excerpt == Text(verbatim: "An offer"))
    }
}
