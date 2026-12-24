import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitCoreTesting
import NamusKitUI

/// A model over `service` for the test's people, in UTC and `locale`, US English by default, dated by `now`, its
/// composing and offers timed on `clock`.
@MainActor
func makeModel(
    _ service: ScriptedConversationService,
    conversation: ConversationRecord.ID = chat.id,
    pageSize: Int = 50,
    actionPolicy: MessageActionPolicy = MessageActionPolicy(),
    offerPolicy: @escaping @Sendable (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step] = {
        $0.responses(for: $1)
    },
    composingTimeout: Duration = .seconds(7),
    locale: Locale = testLocale,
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
        offerPolicy: offerPolicy,
        composingTimeout: composingTimeout,
        calendar: utc,
        locale: locale,
        clock: clock,
        now: now,
        log: log
    )
}

/// The locale the test models write in: US English.
let testLocale = Locale(identifier: "en_US")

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
