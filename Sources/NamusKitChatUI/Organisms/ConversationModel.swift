import Foundation
import NamusKitCore
import NamusKitUI
import Observation

/// The brain of a conversation screen: its timeline of messages, its composer, who's typing, and every action people
/// take on its messages, over the app's ``ConversationService``, in the app's own identifiers.
///
/// The model draws nothing. It turns the conversation's messages into plain values for NamusKitUI's conversation
/// views (a ``TimelineItem`` for each message, day and unread line, with the bubble's ``MessageItem``) and carries out
/// what the views ask, through the service:
///
/// - **Opening.** ``start()`` reads the latest page of history, with the unread messages before it, places the unread
///   line above the first of them, and follows the conversation's changes until ``stop()``. ``loadOlderMessages()``
///   reads the page before, as the person scrolls up.
/// - **Composing.** The ``draft`` is the composer's text. ``startReply(to:)`` and ``startEditing(_:)`` set the
///   ``composerMode`` and the quote above the composer; ``send()`` sends the draft, as a reply when replying, or saves
///   the edit when editing.
/// - **Acting on messages.** ``react(to:with:)``, ``resend(_:)``, ``delete(_:)`` and ``remove(_:)`` act on a
///   message as its ``actions(for:)`` allow, by the ``MessageActionPolicy``; ``markRead(through:)`` marks what the
///   person has seen.
/// - **Typing.** ``updateComposing(_:by:)`` takes what the app's transport hears, and each person shows in
///   ``composingAuthors`` until they stop, send a message, or go quiet for the composing timeout.
/// - **Offers.** ``makeOffer(amount:currencyCode:subject:expirationDate:)`` and
///   ``respond(to:with:amount:expirationDate:)`` send the steps of an offer, each with its sentence as its words, in
///   the person's locale, as its turn and the app's offer policy allow, one answer at a time, and hand back the
///   failure they leave. Each make and counter shows as an ``MessageItem/offer`` card, from ``OfferProgress``, and an
///   open offer lapses on the injected clock while it shows.
///
/// What the screen shows comes from the service's stream of changes, never from what an action returns, so it always
/// matches the store, whichever device or transport made a change. An action that fails, or that the policy no longer
/// allows when it's taken, leaves a ``failure`` for the screen to tell the person.
///
/// ```swift
/// @State private var model = ConversationModel(
///     conversationID: chat.id,
///     service: conversations,
///     people: People(you: me, names: names),
///     log: log
/// )
///
/// var body: some View {
///     ConversationScreen(model: model)
///         .task { await model.start() }
///         .onDisappear { model.stop() }
/// }
/// ```
///
/// Give it the app's NamusKitCore `Log` to see what happens: it writes each action and what it decided under
/// "chat-ui.conversation", with conversations, messages and people only as redacted identifiers, and never a message's
/// words, a reaction, a name or a file.
@MainActor
@Observable
public final class ConversationModel {
    /// Where the model is in opening its conversation.
    public enum Phase: Sendable, Hashable {
        /// Not started, or stopped.
        case idle
        /// Reading the conversation and its latest messages.
        case loading
        /// Showing the conversation and following its changes.
        case ready
        /// There's no such conversation, or it was removed while it showed.
        case missing
        /// The conversation couldn't be read; ``ConversationModel/failure`` says why, and ``ConversationModel/start()``
        /// tries again.
        case failed
    }

    /// The conversation the model shows.
    public let conversationID: ConversationRecord.ID
    /// The conversation as the store holds it, kept current while the model follows it; nil until it's read, and once
    /// it's removed.
    public internal(set) var conversation: ConversationRecord?
    /// Where the model is in opening the conversation.
    public internal(set) var phase: Phase = .idle
    /// The items to show, oldest first: each message, each day's start, and the unread line.
    public internal(set) var timeline: [TimelineItem] = []
    /// Whether the conversation has messages before the oldest shown.
    public internal(set) var hasOlderMessages = false
    /// Whether the model is reading older messages now.
    public internal(set) var isLoadingOlderMessages = false
    /// The composer's text: what ``send()`` sends, or the new words of the message being edited.
    public var draft = ""
    /// What the composer is writing: a new message, a reply, or an edit, with the quote above it.
    public internal(set) var composerMode: ComposerMode = .newMessage
    /// The people composing something in the conversation now, in the order they started.
    public internal(set) var composingAuthors: [ComposingAuthor] = []
    /// The latest action that didn't happen, until ``dismissFailure()``.
    public internal(set) var failure: ConversationFailure?

    /// How the app shows the conversation's people. Set a new one when a name or a picture changes: the timeline, and
    /// those composing, show it at once.
    public var people: any PeopleDirectory {
        didSet {
            rebuildTimeline()
            showComposingAuthorsAsPeopleDo()
            log.debug("The people's names and pictures changed: the timeline and those composing show them")
        }
    }

    /// Where the app keeps the descriptions of attachments' media, or nil. Set a new one when a description arrives:
    /// the timeline shows it at once.
    public var media: (any MediaDirectory)? {
        didSet {
            rebuildTimeline()
            log.debug("The media descriptions changed: the timeline shows them")
        }
    }

    // MARK: Settings

    @ObservationIgnored let service: any ConversationService
    @ObservationIgnored let pageSize: Int
    @ObservationIgnored let runPolicy: RunPolicy
    @ObservationIgnored let actionPolicy: MessageActionPolicy
    @ObservationIgnored let offerPolicy: @Sendable (OfferProgress.Negotiation, PersonID) -> [OfferSummary.Step]
    @ObservationIgnored let composingTimeout: Duration
    @ObservationIgnored let calendar: Calendar
    @ObservationIgnored let locale: Locale
    @ObservationIgnored let stopwatch: Stopwatch
    @ObservationIgnored let now: @Sendable () -> Date
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<Job>()

    // MARK: State behind the timeline

    /// The messages shown, oldest first, each once by its key: two authors' messages with one identifier both show.
    @ObservationIgnored var messages: [MessageRecord] = []
    /// Messages replies quote that are older than those shown, by identifier: the first in history of those found.
    @ObservationIgnored var quotedMessages: [MessageRecord.ID: MessageRecord] = [:]
    /// Quoted messages being looked up now: their replies show no quote yet.
    @ObservationIgnored var pendingQuotes: Set<MessageRecord.ID> = []
    /// Quoted messages looked up and not in the conversation, or removed since: no page reaches them, and they aren't
    /// looked up again.
    @ObservationIgnored var missingQuotes: Set<MessageRecord.ID> = []
    /// Quoted messages whose lookup failed: they aren't looked up again, but a page may still reach them.
    @ObservationIgnored var failedQuoteLookups: Set<MessageRecord.ID> = []
    /// Changes to messages beyond those shown that came while older history was being read, for what the read
    /// brings.
    @ObservationIgnored var heldChanges = HeldChanges()
    /// How many quote lookups have started in the background, for each one's job.
    @ObservationIgnored var quoteLookupCount = 0
    /// Where the unread line goes, as when the conversation opened.
    @ObservationIgnored var unreadDivider: UnreadDivider?
    /// The draft as it was before editing began, to give back when the edit ends.
    @ObservationIgnored var draftBeforeEditing: String?
    /// When each person composing stops showing, as the stopwatch reads.
    @ObservationIgnored var composingDeadlines: [PersonID: Duration] = [:]
    /// Whether a read mark is on its way to the service.
    @ObservationIgnored var isMarkingRead = false
    /// The message to mark read through once the read mark on its way is done.
    @ObservationIgnored var nextReadTarget: MessageRecord.Key?
    /// Where the offers among the messages shown stood when the timeline was last laid out.
    @ObservationIgnored var offerProgress = OfferProgress([], at: .distantPast)
    /// The offers the person just answered, by identifier, until their answer shows or fails: answered no more
    /// meanwhile, so a second tap sends no second step.
    @ObservationIgnored var offerAnswersInFlight: [MessageRecord.Offer.ID: OfferAnswerInFlight] = [:]
    /// Counts starts and stops, so work begun before the latest one drops its result.
    @ObservationIgnored var session = 0

    /// The jobs the model runs tasks for.
    enum Job: Hashable, Sendable {
        /// Following the conversation's changes.
        case following
        /// Waiting for the next person composing to go quiet.
        case composingExpiry
        /// Looking up the messages new replies quote, numbered so lookups don't replace each other.
        case quoteLookup(Int)
        /// Waiting for the next open offer shown to lapse.
        case offerExpiry
    }

    /// The most unread messages read beyond the first page as the conversation opens, so it can open at the first
    /// one.
    static let maximumUnreadAtOpen = 450

    /// Creates a model for one conversation. It reads nothing until ``start()``.
    ///
    /// - Parameters:
    ///   - conversationID: The conversation to show.
    ///   - service: Where the conversation's history and changes come from, and its actions go.
    ///   - people: How the app shows the conversation's people.
    ///   - media: Where the app keeps the descriptions of attachments' media; none by default.
    ///   - pageSize: How many messages a page of history holds; 50 by default. The first page holds the unread
    ///     messages too, up to 450 more.
    ///   - runPolicy: When messages from one author run together; by author and day by default.
    ///   - actionPolicy: Which actions a message allows; edits for 15 minutes by default.
    ///   - offerPolicy: The answers the app's rules allow the person on an offer as it stands, such as no counter past
    ///     a marketplace's last round. It narrows those turn-taking gives, and never widens them; turn-taking alone
    ///     by default.
    ///   - composingTimeout: How long someone shows as composing after the app last heard they were; 7 seconds by
    ///     default.
    ///   - calendar: The calendar whose days the timeline starts and runs break at; the person's by default.
    ///   - locale: The locale an offer's steps are worded in as they're sent; the person's by default.
    ///   - clock: The clock composing times out and offers lapse on. Tests pass one they move by hand.
    ///   - now: The clock the edit and deletion windows, and offers' expiry dates, are measured by.
    ///   - log: Where the model writes what it does, under "chat-ui.conversation".
    public init(
        conversationID: ConversationRecord.ID,
        service: some ConversationService,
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
        precondition(pageSize > 0, "A page holds at least one message.")
        self.conversationID = conversationID
        self.service = service
        self.people = people
        self.media = media
        self.pageSize = pageSize
        self.runPolicy = runPolicy
        self.actionPolicy = actionPolicy
        self.offerPolicy = offerPolicy
        self.composingTimeout = composingTimeout
        self.calendar = calendar
        self.locale = locale
        stopwatch = Stopwatch(clock)
        self.now = now
        var log = log
        log.category = "chat-ui.conversation"
        self.log = log
    }

    // MARK: Opening and closing

    /// Opens the conversation: reads it, its latest messages and the unread ones before them, places the unread line,
    /// looks up the messages their replies quote, and follows its changes until ``stop()``.
    ///
    /// Calling it while the model is open, or opening, does nothing; after a failure, or once the conversation went
    /// missing, it tries again.
    public func start() async {
        switch phase {
        case .loading, .ready:
            log.debug("Open already: the start does nothing")
            return
        case .idle, .missing, .failed:
            break
        }
        session += 1
        let session = session
        phase = .loading
        log.debug("Opening \(redacted: conversationID)")
        // Subscribed before the first read, so no change between the read and the following is missed.
        let changes = await service.updates(in: conversationID)
        let opening: Opening?
        do {
            opening = try await readLatest()
        } catch {
            guard session == self.session else { return }
            phase = .failed
            report(.open, error)
            log.error("Couldn't open \(redacted: conversationID): \(error)")
            return
        }
        guard session == self.session else {
            log.debug("Stopped while opening \(redacted: conversationID): what was read is dropped")
            return
        }
        guard let opening else {
            phase = .missing
            log.warning("There's no conversation \(redacted: conversationID) to open")
            return
        }
        conversation = opening.conversation
        messages = deduplicated(opening.page)
        hasOlderMessages = opening.page.count >= opening.limit
        unreadDivider = UnreadDivider(in: messages, unreadCount: opening.unreadCount)
        // Looked up before the first timeline, so replies show their quotes from the start.
        guard await lookUpQuotes(quotedIDs(in: messages), in: session) else { return }
        phase = .ready
        rebuildTimeline()
        follow(changes, in: session)
        log.notice("""
            Opened \(redacted: conversationID): \(messages.count) messages, \(unreadDivider?.count ?? 0) unread, \
            older ones \(hasOlderMessages)
            """)
    }

    /// Closes the conversation: stops following it and forgets what it showed, keeping the draft and what it replies
    /// to or edits for the next ``start()``.
    public func stop() {
        guard phase != .idle else {
            log.debug("Not open: the stop does nothing")
            return
        }
        forgetShownConversation()
        phase = .idle
        log.notice("Closed \(redacted: conversationID)")
    }

    /// Ends the model's work and forgets what it showed, as it closes or its conversation goes: its tasks, the
    /// conversation, the messages and their quotes, the unread line, paging, quote lookups, read marks and offer
    /// answers under way, and who was composing. The draft and the composer's mode stay; work begun before drops its
    /// result.
    func forgetShownConversation() {
        session += 1
        tasks.cancelAll()
        conversation = nil
        messages = []
        quotedMessages = [:]
        pendingQuotes = []
        missingQuotes = []
        failedQuoteLookups = []
        heldChanges = HeldChanges()
        unreadDivider = nil
        hasOlderMessages = false
        isLoadingOlderMessages = false
        isMarkingRead = false
        nextReadTarget = nil
        offerProgress = OfferProgress([], at: .distantPast)
        offerAnswersInFlight = [:]
        composingDeadlines = [:]
        composingAuthors = []
        timeline = []
    }

    /// Forgets the latest failure, once the screen has told the person.
    public func dismissFailure() {
        guard let failure else { return }
        self.failure = nil
        log.debug("Dismissed the failure to \(public: failure.operation.logName)")
    }

    // MARK: Helpers

    /// The message shown with `key`, or nil.
    public func message(_ key: MessageRecord.Key) -> MessageRecord? {
        messages.first { $0.key == key }
    }

    /// The first message shown with identifier `id`, whoever wrote it, or nil: what a reply naming `id` quotes.
    func shownMessage(withID id: MessageRecord.ID) -> MessageRecord? {
        messages.first { $0.key.id == id }
    }

    /// `page` with each message of the conversation once, by its key, the first copy kept.
    func deduplicated(_ page: [MessageRecord]) -> [MessageRecord] {
        var seen: Set<MessageRecord.Key> = []
        return page.filter { $0.key.conversationID == conversationID && seen.insert($0.key).inserted }
    }

    /// Keeps a failure for the screen to show, and gives it back.
    @discardableResult
    func report(_ operation: ConversationFailure.Operation, _ error: any Error) -> ConversationFailure {
        let failure = ConversationFailure(operation: operation, error: error)
        self.failure = failure
        return failure
    }
}

extension ConversationFailure.Operation {
    /// The operation's name, for logs.
    var logName: String {
        switch self {
        case .open: "open the conversation"
        case .loadOlderMessages: "load older messages"
        case .send: "send"
        case .edit: "edit"
        case .react: "react"
        case .resend: "send again"
        case .delete: "delete for everyone"
        case .remove: "remove from this device"
        }
    }
}
