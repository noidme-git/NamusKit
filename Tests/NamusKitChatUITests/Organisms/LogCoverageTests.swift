import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitUI
import Testing

/// Every operation of the conversation model that reads, changes what the screen shows, decides or fails writes to the
/// log it's given: under "chat-ui.conversation", at the level docs/KITS.md sets, and never with a message's words, a
/// reaction, a name, a file or an identifier in the clear.
///
/// The tests write "zebra" into every text, name, file and identifier, those of people and conversations included, and
/// 🦓 into every reaction, and check that no entry shows them, or a run of hex digits as long as part of a random
/// identifier.
/// They drive the model, an organism, so they sit with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let sink = InMemoryLogSink()
    let redactor = Redactor(salt: Data(0..<32))
    let category = "chat-ui.conversation"

    /// The log every logged part is given: every level, and the test's redactor.
    var log: Log {
        Log(category: "app", sink: sink, minimumLevel: .debug, redactor: redactor, now: { .distantPast })
    }

    /// A model over `service` that writes to the test's log.
    func loggedModel(
        _ service: ScriptedConversationService,
        pageSize: Int = 50,
        clock: ManualClock = ManualClock()
    ) -> ConversationModel {
        ConversationModel(
            conversationID: chat.id,
            service: service,
            people: ZebraPeople(),
            pageSize: pageSize,
            calendar: utc,
            clock: clock,
            now: { at(1_000) },
            log: log
        )
    }

    /// The token an identifier is written as.
    func token(_ identifier: some CustomStringConvertible) -> String {
        redactor.redact(identifier)
    }

    /// A message identifier with "zebra" in it, so a log that wrote it in the clear would show.
    func zid(_ text: String) -> MessageRecord.ID {
        id("zebra-\(text)")
    }

    /// The key of the message with ``zid(_:)`` that `person` wrote in the test's conversation.
    func zkey(_ text: String, from person: TestPerson = asha) -> MessageRecord.Key {
        key("zebra-\(text)", from: person)
    }

    /// Expects an entry at `level` under the model's category whose message holds `fragment`.
    func expectEntry(_ level: LogLevel, _ fragment: String, sourceLocation: SourceLocation = #_sourceLocation) {
        let found = sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(found, "No \(String(describing: level)) entry says \"\(fragment)\"", sourceLocation: sourceLocation)
    }

    /// Expects the test to have logged, every entry to be under the kit's category, and no message to show text the
    /// test wrote, or a run of hex digits as long as part of an identifier.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let entries = sink.entries
        #expect(entries.isEmpty == false, sourceLocation: sourceLocation)
        for entry in entries {
            let isKnown = Set(LogCoverage.categories.values).contains(entry.category)
            #expect(isKnown, "\(entry.category)", sourceLocation: sourceLocation)
            let isPersonal = entry.message.lowercased().contains("zebra") || entry.message.contains("🦓")
            #expect(isPersonal == false, "\(entry.message)", sourceLocation: sourceLocation)
            let showsIdentifier = entry.message.matches(of: /[0-9a-fA-F]{8,}/).contains { run in
                run.output.contains(where: \.isLetter)
            }
            #expect(showsIdentifier == false, "\(entry.message)", sourceLocation: sourceLocation)
        }
    }

    /// A message from Asha with "zebra" in its words and identifier.
    func zebraIncoming(
        _ name: String,
        at seconds: TimeInterval,
        isRead: Bool = true,
        inReplyTo: MessageRecord.ID? = nil
    ) -> MessageRecord {
        incoming("zebra \(name)", id: "zebra-\(name)", at: seconds, inReplyTo: inReplyTo, isRead: isRead)
    }

    /// A message the person sent, with "zebra" in its words and identifier.
    func zebraOutgoing(_ name: String, at seconds: TimeInterval, status: DeliveryStatus = .sent) -> MessageRecord {
        outgoing("zebra \(name)", id: "zebra-\(name)", at: seconds, status: status)
    }
}

/// Names everyone "zebra".
private struct ZebraPeople: PeopleDirectory {
    var you = yourID

    func author(_ person: PersonID) -> AuthorSummary {
        AuthorSummary(id: person, name: "zebra name", colorSeed: "zebra seed")
    }
}

// MARK: - Opening and following

extension LogCoverageTests {
    @Test func openingAndClosingLog() async {
        let missing = loggedModel(ScriptedConversationService(conversation: nil))
        await missing.start()
        let failing = ScriptedConversationService()
        await failing.fail(.loadConversation, with: ScriptedError())
        let failed = loggedModel(failing)
        await failed.start()
        failed.dismissFailure()

        let service = ScriptedConversationService(messages: [zebraIncoming("a", at: 1, isRead: false)])
        let model = loggedModel(service)
        model.stop()
        await model.start()
        await model.start()
        model.stop()

        let held = ScriptedConversationService()
        await held.hold(.loadPage)
        let interrupted = loggedModel(held)
        let opening = Task { await interrupted.start() }
        #expect(await eventually { await held.heldCount(.loadPage) == 1 })
        interrupted.stop()
        await held.release(.loadPage)
        await opening.value

        let chatToken = token(chat.id)
        expectEntry(.warning, "There's no conversation \(chatToken) to open")
        expectEntry(.error, "Couldn't open \(chatToken): ScriptedError")
        expectEntry(.debug, "Dismissed the failure to open the conversation")
        expectEntry(.debug, "Not open: the stop does nothing")
        expectEntry(.debug, "Opening \(chatToken)")
        expectEntry(.notice, "Opened \(chatToken): 1 messages, 1 unread, older ones false")
        expectEntry(.debug, "Open already: the start does nothing")
        expectEntry(.notice, "Closed \(chatToken)")
        expectEntry(.debug, "Stopped while opening \(chatToken): what was read is dropped")
        expectNothingPersonal()
    }

    @Test func followingLogs() async throws {
        let service = ScriptedConversationService(messages: [
            zebraIncoming("a", at: 950),
            zebraOutgoing("b", at: 960)
        ])
        let model = loggedModel(service)
        await model.start()
        await service.save(chat)
        await service.deliver(zebraIncoming("c", at: 970))
        let ravis = incoming("zebra ravi's", id: "zebra-a", from: ravi, at: 980)
        await service.publish(.messagesSaved([ravis]))
        model.startReply(to: zkey("a"))
        await service.publish(.messagesRemoved([zkey("a")]))
        #expect(await eventually { model.composerMode == .newMessage })
        model.startEditing(zkey("b", from: you))
        var deleted = zebraOutgoing("b", at: 960)
        deleted.isDeleted = true
        deleted.body = MessageRecord.Body(text: "")
        await service.deliver(deleted)
        #expect(await eventually { model.composerMode == .newMessage && model.item("zebra-b")?.isDeleted == true })
        model.people = ZebraPeople()
        model.media = TestMedia(descriptors: ["zebra-file": try descriptor(.photo)])
        await service.publish(.conversationRemoved)
        #expect(await eventually { model.phase == .missing })

        expectEntry(.debug, "The conversation changed: a request false")
        expectEntry(.debug, "Showed 1 saved messages: 1 new, a change true")
        expectEntry(.notice, "The message the composer was about was removed: the reply or edit ends")
        expectEntry(.debug, "Took 1 removed messages out of the timeline")
        expectEntry(.notice, "The message being edited was deleted: the edit ends")
        expectEntry(.debug, "The people's names and pictures changed: the timeline and those composing show them")
        expectEntry(.debug, "The media descriptions changed: the timeline shows them")
        expectEntry(.notice, "Conversation \(token(chat.id)) was removed while it showed")
        expectNothingPersonal()
    }

    @Test func pagingAndQuotesLog() async {
        let older = zebraIncoming("older", at: -5_000)
        let messages = [older] + (0..<6).map { zebraIncoming("m\($0)", at: Double($0)) }
            + [
                zebraIncoming("reply", at: 10, inReplyTo: zid("older")),
                zebraIncoming("lost", at: 11, inReplyTo: zid("gone"))
            ]
        let service = ScriptedConversationService(messages: messages)
        let model = loggedModel(service, pageSize: 2)
        await model.loadOlderMessages()
        await model.start()
        await service.hold(.loadPage)
        let reading = Task { await model.loadOlderMessages() }
        #expect(await eventually { model.isLoadingOlderMessages })
        await model.loadOlderMessages()
        await service.release(.loadPage)
        await reading.value
        await service.fail(.loadPage, with: ScriptedError())
        await model.loadOlderMessages()
        #expect(await model.loadOlderMessages(through: zkey("m1")))
        _ = await model.loadOlderMessages(through: zkey("nowhere"))
        await model.loadOlderMessages()
        await service.fail(.loadMessages, with: ScriptedError())
        await service.deliver(zebraIncoming("late reply", at: 20, inReplyTo: zid("missing")))
        #expect(await eventually { model.item("zebra-late reply")?.quote != nil })

        let chatToken = token(chat.id)
        expectEntry(.debug, "Not open: no older messages read")
        expectEntry(.debug, "Looked up 2 quoted messages: 1 found")
        expectEntry(.debug, "Reading older messages already")
        expectEntry(.debug, "Reading older messages of \(chatToken)")
        expectEntry(.info, "Read 2 older messages of \(chatToken), more true")
        expectEntry(.error, "Couldn't read older messages of \(chatToken): ScriptedError")
        expectEntry(.info, "Showing message \(token(zkey("m1"))),")
        expectEntry(.debug, "Message \(token(zkey("nowhere"))) isn't in the conversation's history as read")
        expectEntry(.debug, "No older messages to read")
        expectEntry(.warning, "Couldn't look up 1 quoted messages: their quotes show as unavailable: ScriptedError")
        expectNothingPersonal()
    }

    @Test func aLongJumpLogs() async {
        let service = ScriptedConversationService(messages: (0..<30).map { zebraIncoming("m\($0)", at: Double($0)) })
        let model = loggedModel(service, pageSize: 1)
        await model.start()
        _ = await model.loadOlderMessages(through: zkey("m0"))
        expectEntry(.warning, "Message \(token(zkey("m0"))) is more than 20 pages back: stopped reading")
        expectNothingPersonal()
    }
}

// MARK: - Composing and acting

extension LogCoverageTests {
    @Test func sendingLogs() async {
        let service = ScriptedConversationService(messages: [zebraIncoming("q", at: 950)])
        let model = loggedModel(service)
        model.draft = "zebra early"
        await model.send()
        await model.start()
        model.cancelReplyOrEdit()
        model.startReply(to: zkey("q"))
        model.cancelReplyOrEdit()
        model.startReply(to: zkey("q"))
        model.draft = "zebra words"
        await model.send()
        model.draft = " "
        await model.send()
        await service.fail(.send, with: ScriptedError())
        model.draft = "zebra too large"
        await model.send()
        let photo = MessageRecord.Attachment(reference: "zebra-file", contentType: "image/jpeg", name: "zebra.jpg")
        await model.send([photo], caption: "zebra caption")
        let part = MessageRecord.Part(kind: "zebra-kind", version: 1, payload: Data("zebra payload".utf8))
        await model.send(part, text: "zebra item")
        await model.send(part, text: " ")

        let request = ConversationRecord(id: chat.id, kind: .direct, person: asha.id, isRequest: true)
        let requestModel = loggedModel(ScriptedConversationService(conversation: request))
        await requestModel.start()
        requestModel.draft = "zebra hello"
        await requestModel.send()

        let chatToken = token(chat.id)
        expectEntry(.warning, "Not open: nothing sent")
        expectEntry(.debug, "Neither replying nor editing: nothing to cancel")
        expectEntry(.info, "Replying to \(token(zkey("q")))")
        expectEntry(.info, "Cancelled the reply to \(token(zkey("q")))")
        expectEntry(.info, "in \(chatToken): 0 attachments, a part false, an offer step none, a reply true")
        expectEntry(.info, "in \(chatToken): 1 attachments, a part false, an offer step none, a reply false")
        expectEntry(.info, "in \(chatToken): 0 attachments, a part true, an offer step none, a reply false")
        expectEntry(.warning, "A part needs fallback words: nothing sent")
        expectEntry(.warning, "Nothing to send: the message is empty")
        expectEntry(.error, "Couldn't send a message in \(chatToken): ScriptedError")
        expectEntry(.warning, "Conversation \(chatToken) is a request: accept it before sending")
        expectNothingPersonal()
    }

    @Test func editingLogs() async {
        let service = ScriptedConversationService(messages: [zebraOutgoing("mine", at: 960)])
        let model = loggedModel(service)
        await model.start()
        model.draft = "zebra before"
        model.startEditing(zkey("mine", from: you))
        model.cancelReplyOrEdit()
        model.startEditing(zkey("mine", from: you))
        model.draft = " "
        await model.send()
        model.draft = "zebra mine"
        await model.send()
        model.startEditing(zkey("mine", from: you))
        model.draft = "zebra changed"
        await model.send()
        model.startEditing(zkey("mine", from: you))
        await service.fail(.edit, with: ScriptedError())
        model.draft = "zebra failed"
        await model.send()

        let mine = token(zkey("mine", from: you))
        expectEntry(.info, "Editing \(mine)")
        expectEntry(.info, "Cancelled editing \(mine)")
        expectEntry(.warning, "The new words of \(mine) are empty: the edit isn't saved")
        expectEntry(.debug, "The words of \(mine) didn't change: nothing to save")
        expectEntry(.info, "Saved the new words of \(mine)")
        expectEntry(.error, "Couldn't save the new words of \(mine): ScriptedError")
        expectNothingPersonal()
    }

    @Test func actionsLog() async {
        let service = ScriptedConversationService(messages: [
            zebraIncoming("theirs", at: 950),
            zebraOutgoing("mine", at: 960),
            zebraOutgoing("lost", at: 970, status: .failed)
        ])
        let model = loggedModel(service)
        await model.react(to: zkey("theirs"), with: "🦓")
        await model.start()
        await model.react(to: zkey("theirs"), with: "🦓")
        #expect(await eventually { model.item("zebra-theirs")?.reactions.isEmpty == false })
        await model.react(to: zkey("theirs"), with: "🦓")
        #expect(await eventually { model.item("zebra-theirs")?.reactions.isEmpty == true })
        await model.react(to: zkey("theirs"), with: nil)
        await service.fail(.react, with: ScriptedError())
        await model.react(to: zkey("theirs"), with: "🦓")
        await model.react(to: zkey("nowhere"), with: "🦓")
        await model.delete(zkey("theirs"))
        await service.fail(.resend, with: ScriptedError())
        await model.resend(zkey("lost", from: you))
        await model.resend(zkey("lost", from: you))
        await model.delete(zkey("mine", from: you))
        await service.fail(.delete, with: ScriptedError())
        await model.delete(zkey("lost", from: you))
        await model.remove(zkey("theirs"))
        await service.fail(.removeMessage, with: ScriptedError())
        await model.remove(zkey("lost", from: you))

        let theirs = token(zkey("theirs"))
        expectEntry(.warning, "Message \(theirs): turned down reacting, the conversation isn't open")
        expectEntry(.info, "Reacted to \(theirs)")
        expectEntry(.info, "Took back the reaction to \(theirs)")
        expectEntry(.debug, "No reaction to \(theirs) to take back")
        expectEntry(.error, "Couldn't react to \(theirs): ScriptedError")
        expectEntry(.warning, "Message \(token(zkey("nowhere"))): turned down reacting, it isn't shown")
        expectEntry(.warning, "Message \(theirs): turned down deleting for everyone, it doesn't allow it now")
        expectEntry(.info, "Sending \(token(zkey("lost", from: you))) again")
        expectEntry(.error, "Couldn't send \(token(zkey("lost", from: you))) again: ScriptedError")
        expectEntry(.info, "Deleted \(token(zkey("mine", from: you))) for everyone")
        expectEntry(.error, "Couldn't delete \(token(zkey("lost", from: you))) for everyone: ScriptedError")
        expectEntry(.info, "Removed \(theirs) from this device")
        expectEntry(.error, "Couldn't remove \(token(zkey("lost", from: you))) from this device: ScriptedError")
        expectNothingPersonal()
    }
}
