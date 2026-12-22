import NamusKitCore
import SwiftUI

/// A template's requests for more: the one owner of when a template asks the app for more rows, cards or items, and
/// of a request that failed.
///
/// The end of the content coming into view asks, unless a request is still running. The pager runs the app's request
/// in a task of its own, so neither a count that changes while it runs nor the end going out of view cancels it or
/// starts a second. While the end is still in view, the pager asks again once the content holds more than it did as
/// the last request began: as that request returns, or as what came is drawn, so a page too short to push the end out
/// of view never stops the paging. Whatever added them counts, so rows that arrive at the far end while the end is in
/// view, such as a conversation's new items, bring one more request, and an app's request must cope with being called
/// again after it found nothing. Content that holds as many or fewer, as when the app takes a row of its own away as a
/// request starts and puts it back as the request ends, asks again only the next time the end comes into view, so the
/// template never asks in a loop.
///
/// A request that throws stops the paging: the pager notes which failed, so the template shows Try Again in place of
/// its progress indicator, and asks nothing more, as the end comes into view or as rows are drawn, until people tap
/// Try Again, which asks at once, or the content holds more than it did as the request began or as it failed,
/// whichever was more, so a row the app puts back as the request fails never makes it ask again. A request that throws
/// because it was cancelled, `CancellationError`, ended as one that found nothing does: there's no one to tell.
///
/// A pull to refresh gives the app's content anew: once the app's refresh returns, a request that failed is past and
/// the count starts afresh, however many the refresh brought, and the pager asks at once where the end is in view, or
/// as it next comes into view. A request still running as the refresh returns asked for content that's gone, so it
/// counts for nothing: where it fails, it's written, but no Try Again shows on the new content; as it ends, the pager
/// asks for the new content, where the end is in view and the refresh, or the end coming into view since, asked while
/// it ran. Requests never overlap, so the app's request is never called while another runs.
@MainActor
@Observable
final class TemplatePager {
    /// How many requests the template made.
    @ObservationIgnored private(set) var requests = 0
    /// The number of the request that failed, while the template shows Try Again for it; nil while none has. The one
    /// part of the pager a view reads as it draws.
    private(set) var failedRequest: Int?
    /// Whether the end of the content is in view.
    @ObservationIgnored private var isEndInView = false
    /// How many rows, cards or items the content holds, as last drawn.
    @ObservationIgnored private var count = 0
    /// How many the content held as the last request began, or as it failed where that was more; nil before the first
    /// and after a refresh.
    @ObservationIgnored private var countAsked: Int?
    /// How many times the app's refresh returned, each giving the content anew.
    @ObservationIgnored private var refreshes = 0
    /// The refreshes that had returned as the running request began; nil while none runs. A request begun before the
    /// last refresh asked for content that's gone.
    @ObservationIgnored private var runningSince: Int?
    /// The app's request that the refresh, or the end coming into view since, asked with while a request begun before
    /// the refresh ran: what the pager asks with as that one ends, for the new content.
    @ObservationIgnored private var owedAsk: (@MainActor () async throws -> Void)?

    /// Whether a request is running.
    var isRequesting: Bool {
        runningSince != nil
    }

    /// A pager that has asked for nothing yet; or, given `failedRequest`, one whose request of that number failed, so
    /// its template shows Try Again from the start, as a gallery sample of that state does, which a drawing can't wait
    /// for.
    init(failedRequest: Int? = nil) {
        self.failedRequest = failedRequest
        requests = failedRequest ?? 0
    }

    /// The end of the content came into view, after `count` rows, cards or items: where no request is running and
    /// none failed, writes the request to `events` and runs the app's `loadMore` in a task of the pager's own, which
    /// it returns; otherwise does nothing and returns nil. What the end's view calls as it appears, and what a test
    /// asks through.
    @discardableResult
    func endAppeared<Events: TemplateEvents>(
        count: Int,
        loadMore: @escaping @MainActor () async throws -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        isEndInView = true
        self.count = count
        guard failedRequest == nil else { return nil }
        return ask(loadMore: loadMore, events: events)
    }

    /// The end of the content went out of view: a request that returns now asks nothing more until it comes back.
    func endDisappeared() {
        isEndInView = false
    }

    /// The content now holds `count` rows, cards or items, as drawn: where it holds more than it did as a request
    /// began or failed, whichever was more, the failure is past; then, where the end is in view, no request is running
    /// or failed and the content holds more than it did as the last one began, asks again, as the end coming into view
    /// does; otherwise does nothing and returns nil.
    @discardableResult
    func countChanged<Events: TemplateEvents>(
        to count: Int,
        loadMore: @escaping @MainActor () async throws -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        self.count = count
        if failedRequest != nil, let asked = countAsked, count > asked {
            failedRequest = nil
        }
        return askAgain(loadMore: loadMore, events: events)
    }

    /// People tapped Try Again after a request failed: writes it to `events` and asks at once, the failure past, in
    /// a task of the pager's own, which it returns; where none failed, does nothing and returns nil.
    @discardableResult
    func retry<Events: TemplateEvents>(
        loadMore: @escaping @MainActor () async throws -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        guard failedRequest != nil, !isRequesting else { return nil }
        events.retried()
        failedRequest = nil
        return ask(loadMore: loadMore, events: events)
    }

    /// What a template's pull to refresh runs in place of the app's `refresh`: the app's refresh, then, once it
    /// returns, the content counted afresh and any failure past; where the end is in view, it asks at once, given
    /// `loadMore`, as the end coming into view does, in a task the refresh doesn't wait on. Nil where `refresh` is,
    /// so the template offers a pull to refresh exactly where the app gives one.
    func refreshAction<Events: TemplateEvents>(
        running refresh: (@MainActor () async -> Void)?,
        loadMore: (@MainActor () async throws -> Void)?,
        events: Events
    ) -> (@MainActor () async -> Void)? {
        guard let refresh else { return nil }
        return { [weak self] in
            await refresh()
            self?.refreshed(loadMore: loadMore, events: events)
        }
    }

    /// The app's refresh returned: the failure is past, what the content held is forgotten, and a request still
    /// running asked for content that's gone; where the end is in view and there's more to ask for, asks, at once or
    /// as that request ends.
    private func refreshed<Events: TemplateEvents>(
        loadMore: (@MainActor () async throws -> Void)?,
        events: Events
    ) {
        refreshes += 1
        failedRequest = nil
        countAsked = nil
        owedAsk = nil
        guard isEndInView, let loadMore else { return }
        ask(loadMore: loadMore, events: events)
    }

    /// Asks again where the end is in view, no request failed and the content holds more than it did as the last
    /// request began; never where it holds as many or fewer, so a row that comes and goes around each request can't
    /// make it ask in a loop.
    @discardableResult
    private func askAgain<Events: TemplateEvents>(
        loadMore: @escaping @MainActor () async throws -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        guard failedRequest == nil, isEndInView, let asked = countAsked, count > asked else { return nil }
        return ask(loadMore: loadMore, events: events)
    }

    /// Where no request is running, writes one and runs it in a task of its own; when it returns, asks again where the
    /// content then holds more than it did as the request began and the end is still in view; when it fails, notes
    /// it and writes it. While a request begun before the last refresh runs, keeps `loadMore` to ask with as it ends.
    @discardableResult
    private func ask<Events: TemplateEvents>(
        loadMore: @escaping @MainActor () async throws -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        if let runningSince {
            if runningSince != refreshes {
                owedAsk = loadMore
            }
            return nil
        }
        runningSince = refreshes
        requests += 1
        countAsked = count
        let request = requests
        let since = refreshes
        events.loadMoreRequested(request: request)
        return Task { [weak self] in
            let failure = await Self.failure(of: loadMore)
            guard let self else { return }
            runningSince = nil
            if since != refreshes {
                if let failure {
                    events.pageFailed(request: request, error: failure)
                }
                askOwed(events: events)
            } else if let failure {
                failedRequest = request
                // A row taken away while it ran and put back as it failed is no more than the content held as it began.
                countAsked = max(countAsked ?? count, count)
                events.pageFailed(request: request, error: failure)
            } else {
                askAgain(loadMore: loadMore, events: events)
            }
        }
    }

    /// A request begun before the last refresh ended: asks for the new content where the refresh, or the end coming
    /// into view since, asked while it ran, and the end is still in view.
    private func askOwed<Events: TemplateEvents>(events: Events) {
        guard let loadMore = owedAsk else { return }
        owedAsk = nil
        guard isEndInView, failedRequest == nil else { return }
        ask(loadMore: loadMore, events: events)
    }

    /// Runs the app's `loadMore`, and returns what it failed with: nil where it returned, or threw because it was
    /// cancelled, which is no failure.
    private static func failure(of loadMore: @MainActor () async throws -> Void) async -> (any Error)? {
        do {
            try await loadMore()
            return nil
        } catch {
            return AwaitedWork.wasCancelled(error) ? nil : error
        }
    }
}

/// Placed after a template's last row or card, or before its oldest item: the system's progress indicator while the
/// template's pager can ask for more, and Try Again in its place once a request failed, which asks at once; it tells
/// the pager when it comes into view and goes, and how many rows, cards or items the content holds, so the pager asks
/// for more.
///
/// As a request fails, VoiceOver hears "Couldn't load", once; Try Again then waits where the progress indicator was,
/// read after the last row or card. No words on screen say the request failed: Try Again stands for it.
struct TemplateLoadMore<Events: TemplateEvents>: View {
    let pager: TemplatePager
    /// How many rows, cards or items the content holds.
    let count: Int
    let loadMore: @MainActor () async throws -> Void

    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log

    var body: some View {
        ZStack {
            if pager.failedRequest == nil {
                ProgressView()
            } else {
                Button(action: retry) {
                    Text(KitWords.tryAgain)
                }
                .buttonStyle(TextButtonStyle())
                .viewAccessibility(TemplatePagerLook.retryAccessibility) { (_: TemplatePagerLook.Action) in
                    retry()
                }
            }
        }
        .frame(maxWidth: .infinity)
        .onAppear {
            pager.endAppeared(count: count, loadMore: loadMore, events: Events(log: log))
        }
        .onDisappear {
            pager.endDisappeared()
        }
        .onChange(of: count) { _, count in
            pager.countChanged(to: count, loadMore: loadMore, events: Events(log: log))
        }
        .onChange(of: pager.failedRequest) { _, failed in
            if failed != nil {
                FailureAnnouncement.announceLoadFailed(in: locale, through: announcer)
            }
        }
    }

    /// What Try Again does: asks again, through the pager, which writes it.
    private func retry() {
        pager.retry(loadMore: loadMore, events: Events(log: log))
    }
}

/// Placed after a template's last row or card once there's no more to ask for: the app's end row, such as a line that
/// says so, across the template's width; written at debug as it comes into view.
struct TemplateEnd<Events: TemplateEvents, Content: View>: View {
    let content: Content

    @EnvironmentLog private var log

    var body: some View {
        content
            .frame(maxWidth: .infinity)
            .onAppear {
                Events(log: log).reachedEnd()
            }
    }
}

/// The rules of a template's row for more: what Try Again gives VoiceOver.
enum TemplatePagerLook {
    /// What the row does.
    enum Action {
        /// Asks for more again, after a request failed.
        case retry
    }

    /// What VoiceOver hears of Try Again: the button's own words and trait, as the system reads them, its activation
    /// asking again through the pager.
    static let retryAccessibility = ViewAccessibility(activation: ViewAccessibility.ActionValue(Action.retry))
}
