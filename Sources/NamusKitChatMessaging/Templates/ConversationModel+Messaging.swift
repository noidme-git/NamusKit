import Foundation
import NamusKitChatUI
import NamusKitCore
import NamusKitMessaging
import NamusKitUI

extension ConversationModel {
    /// Creates a model of a NamusKitMessaging conversation, read from `store` and acted on through `messenger`, with a
    /// ``MessengerConversationService`` between them and the screen. It reads nothing until `start()`.
    ///
    /// ```swift
    /// let model = ConversationModel(conversation: chat.id, messenger: messenger, store: store, people: people)
    /// ```
    ///
    /// - Parameters:
    ///   - conversation: The conversation to show.
    ///   - messenger: The messenger that sends, edits, deletes, reacts and marks read.
    ///   - store: The store the messenger was made with.
    ///   - offerKind: The kind of part the messenger sends offers as: the one it was given, `Message.Offer.defaultKind`
    ///     by default.
    ///   - people: How the app shows the conversation's people, each named by their fingerprint's `PersonID`.
    ///   - media: Where the app keeps the descriptions of attachments' media; none by default.
    ///   - pageSize: How many messages a page of history holds; 50 by default. The first page holds the unread
    ///     messages too, up to 450 more.
    ///   - runPolicy: When messages from one author run together; by author and day by default.
    ///   - actionPolicy: Which actions a message allows; edits for 15 minutes by default.
    ///   - offerPolicy: The answers the app's rules allow the person on an offer as it stands; turn-taking alone by
    ///     default.
    ///   - composingTimeout: How long someone shows as composing after the app last heard they were; 7 seconds by
    ///     default.
    ///   - calendar: The calendar whose days the timeline starts and runs break at; the person's by default.
    ///   - locale: The locale an offer's steps are worded in as they're sent; the person's by default.
    ///   - clock: The clock composing times out and offers lapse on. Tests pass one they move by hand.
    ///   - now: The clock the edit and deletion windows, and offers' expiry dates, are measured by.
    ///   - log: Where the model writes what it does, under "chat-ui.conversation".
    public convenience init(
        conversation: Conversation.ID,
        messenger: Messenger,
        store: MessageStore,
        offerKind: Message.Part.Kind = Message.Offer.defaultKind,
        people: some PeopleDirectory,
        media: (any MediaDirectory)? = nil,
        pageSize: Int = 50,
        runPolicy: RunPolicy = RunPolicy(),
        actionPolicy: MessageActionPolicy = MessageActionPolicy(),
        offerPolicy: @escaping @Sendable (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step] = {
            $0.responses(for: $1)
        },
        composingTimeout: Duration = .seconds(7),
        calendar: Calendar = .autoupdatingCurrent,
        locale: Locale = .autoupdatingCurrent,
        clock: some Clock<Duration> = ContinuousClock(),
        now: @escaping @Sendable () -> Date = { Date() },
        log: Log = .disabled
    ) {
        self.init(
            conversationID: ConversationRecord.ID(conversation),
            service: MessengerConversationService(messenger: messenger, store: store, offerKind: offerKind),
            people: people,
            media: media,
            pageSize: pageSize,
            runPolicy: runPolicy,
            actionPolicy: actionPolicy,
            offerPolicy: offerPolicy,
            composingTimeout: composingTimeout,
            calendar: calendar,
            locale: locale,
            clock: clock,
            now: now,
            log: log
        )
    }
}
