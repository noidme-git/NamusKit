import Foundation
import NamusKitNostr

/// The operator's removals as an operator feed reads them: in pages, newest first, from the date it has read them up
/// to, and when that date may move.
///
/// Relays send at most a filter's limit of stored events, newest first, and cap the limit, so the feed asks for a page
/// of removals at a time and, while a page comes back full, for the page before it: up to the second its oldest
/// removal was made, with room for the removals of that second it held (``PageMark``). A catch-up runs from a request
/// for the removals since the date, until a page comes back short, or full down to the date's own second, which the
/// catch-up that moved the date there read whole; only then does the date move, to the newest removal the catch-up
/// read. After it, a removal moves the date at once.
///
/// An end of stored events after a relay closed the subscription isn't a page's end: a relay pool sends it once every
/// relay has answered, and a relay that closed counts as one that answered. What came stands, the date stays, and the
/// page is asked for again. Pure value code: it doesn't log.
struct RemovalPages: Sendable {
    /// How a request's stored events ended, and what the feed does next.
    enum End: Sendable, Hashable {
        /// A relay closed the subscription before the end: what came stands, but the date stays.
        case cutShort
        /// The page came back full: the feed asks at once for the page before it.
        case fullPage
        /// Every removal since the date is read: the date moves to `newest`, the newest removal the catch-up read, when
        /// it read one. When the request was for an older page, the feed asks again, to follow what's new.
        case caughtUp(newest: Date?, asksAgain: Bool)
    }

    /// A catch-up under way: the newest removal it read, and where its next page starts.
    private struct CatchUp: Sendable {
        var newest: Date?
        var mark: PageMark?
    }

    /// The request whose stored events the relays are sending, from its asking until their end.
    private struct Round: Sendable {
        /// The page of removals it asked for.
        let removals: Filter
        /// The events the relays sent that the page matches.
        var events: [Event] = []
        /// Whether a relay closed the subscription before the end.
        var wasClosed = false
    }

    /// How many removals a request asks for, past those of the second the page before ended in.
    let pageSize: Int
    private var catchUp: CatchUp?
    private var round: Round?

    /// Reads removals `pageSize` at a time, at least 1.
    init(pageSize: Int) {
        self.pageSize = max(1, pageSize)
    }

    /// Whether the relays are sending the stored events of the request asked last: until their end.
    var isReadingStored: Bool {
        round != nil
    }

    /// `removals`, the filter of every removal since the date they were read up to, narrowed to the next page.
    func page(of removals: Filter) -> Filter {
        var page = removals
        page.until = catchUp?.mark?.until
        page.limit = pageSize + (catchUp?.mark?.seen.count ?? 0)
        return page
    }

    /// Notes a request for the page of removals `page`, in place of the one before; a catch-up begins with it, unless
    /// one is under way.
    mutating func asked(_ page: Filter) {
        if catchUp == nil {
            catchUp = CatchUp()
        }
        round = Round(removals: page)
    }

    /// Notes an event the relays sent: it counts towards the page when the page matches it, whatever the feed makes
    /// of it, as the relays count it.
    mutating func received(_ event: Event) {
        guard round?.removals.matches(event) == true else { return }
        round?.events.append(event)
    }

    /// Notes a removal dated `date` the feed took, and gives the date removals were read up to may move to at once:
    /// `date`, once caught up; nil while a catch-up is under way, which moves the date at its end.
    mutating func took(removalAt date: Date) -> Date? {
        guard var underWay = catchUp else { return date }
        underWay.newest = max(underWay.newest ?? .distantPast, date)
        catchUp = underWay
        return nil
    }

    /// Notes that a relay closed the subscription.
    mutating func closed() {
        round?.wasClosed = true
    }

    /// Notes the end of the request's stored events, and how it ended; nil when no request was waiting for one.
    ///
    /// A page that filled its limit has a page before it, unless its oldest removal was made in the second the
    /// request reads from: every removal the page before could hold was made in that second too, and the catch-up
    /// that moved the date there read them all.
    mutating func ended() -> End? {
        guard let round else { return nil }
        self.round = nil
        guard !round.wasClosed else { return .cutShort }
        let limit = round.removals.limit ?? pageSize
        if round.events.count >= limit,
           let mark = PageMark.after(round.events, limit: limit, continuing: catchUp?.mark),
           mark.until > round.removals.since ?? .distantPast {
            catchUp?.mark = mark
            return .fullPage
        }
        let finished = catchUp
        catchUp = nil
        return .caughtUp(newest: finished?.newest, asksAgain: finished?.mark != nil)
    }

    /// Forgets the catch-up and the request under way.
    mutating func reset() {
        catchUp = nil
        round = nil
    }
}
