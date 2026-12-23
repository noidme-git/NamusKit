import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting

/// A model over `service` for the test's people, in UTC, dated by `now`, its composing timed on `clock`.
@MainActor
func makeModel(
    _ service: ScriptedConversationService,
    conversation: ConversationRecord.ID = chat.id,
    pageSize: Int = 50,
    actionPolicy: MessageActionPolicy = MessageActionPolicy(),
    composingTimeout: Duration = .seconds(7),
    clock: ManualClock = ManualClock(),
    now: @escaping @Sendable () -> Date = { at(1_000) },
    log: Log = .disabled
) -> ConversationModel {
    ConversationModel(
        conversationID: conversation,
        service: service,
        people: TestPeople(),
        pageSize: pageSize,
        actionPolicy: actionPolicy,
        composingTimeout: composingTimeout,
        calendar: utc,
        clock: clock,
        now: now,
        log: log
    )
}

/// How many turns other tasks get before a test decides: far beyond what any change here takes.
let settleTurns = 10_000

/// Lets other tasks run until `condition` holds, without sleeping: true once it holds, false if it never does within
/// ``settleTurns`` turns.
@MainActor
func eventually(_ condition: @MainActor () async -> Bool) async -> Bool {
    for _ in 0..<settleTurns {
        if await condition() { return true }
        await Task.yield()
    }
    return await condition()
}

/// Lets other tasks run for a while, for a test that checks something doesn't happen: as many turns as
/// ``eventually(_:)`` allows a change that does happen.
@MainActor
func settle() async {
    for _ in 0..<settleTurns {
        await Task.yield()
    }
}

extension ConversationModel {
    /// The identifiers of the messages the timeline shows, in order.
    var shownIDs: [MessageRecord.ID] {
        timeline.messageItems.map(\.id.id)
    }

    /// The keys of the messages the timeline shows, in order.
    var shownKeys: [MessageRecord.Key] {
        timeline.messageItems.map(\.id)
    }

    /// The item the timeline shows for the message with `text` as its identifier, the first if two authors use it.
    func item(_ text: String) -> MessageItem? {
        timeline.messageItems.first { $0.id.id == id(text) }
    }
}
