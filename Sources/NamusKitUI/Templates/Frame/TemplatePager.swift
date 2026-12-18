import NamusKitCore
import SwiftUI

/// A template's requests for more: the one owner of when a template asks the app for more rows, cards or items.
///
/// The end of the content coming into view asks, unless a request is still running. The pager runs the app's request
/// in a task of its own, so neither a count that changes while it runs nor the end going out of view cancels it or
/// starts a second. A request that brought something, so the content no longer holds the count it began with, asks
/// again while the end is still in view: as it returns, or as what it brought is drawn, so a page too short to push the
/// end out of view never stops the paging. A request that brought nothing asks again only the next time the end comes
/// into view, such as after a pull to refresh, so the template never asks in a loop.
@MainActor
final class TemplatePager {
    /// How many requests the template made.
    private(set) var requests = 0
    /// Whether a request is running.
    private(set) var isRequesting = false
    /// Whether the end of the content is in view.
    private var isEndInView = false
    /// How many rows, cards or items the content holds, as last drawn.
    private var count = 0
    /// How many the content held as the last request began; nil before the first.
    private var countAsked: Int?

    /// The end of the content came into view, after `count` rows, cards or items: where no request is running, writes
    /// the request to `events` and runs the app's `loadMore` in a task of the pager's own, which it returns; while one
    /// runs, does nothing and returns nil. What the end's view calls as it appears, and what a test asks through.
    @discardableResult
    func endAppeared<Events: TemplateEvents>(
        count: Int,
        loadMore: @escaping @MainActor () async -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        isEndInView = true
        self.count = count
        return ask(loadMore: loadMore, events: events)
    }

    /// The end of the content went out of view: a request that returns now asks nothing more until it comes back.
    func endDisappeared() {
        isEndInView = false
    }

    /// The content now holds `count` rows, cards or items, as drawn: where the end is in view, no request is running
    /// and the last one began with another count, so it brought something, asks again, as the end coming into view
    /// does; otherwise does nothing and returns nil.
    @discardableResult
    func countChanged<Events: TemplateEvents>(
        to count: Int,
        loadMore: @escaping @MainActor () async -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        self.count = count
        return askAgain(loadMore: loadMore, events: events)
    }

    /// Asks again where the end is in view and the content's count isn't the one the last request began with.
    @discardableResult
    private func askAgain<Events: TemplateEvents>(
        loadMore: @escaping @MainActor () async -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        guard isEndInView, count != countAsked else { return nil }
        return ask(loadMore: loadMore, events: events)
    }

    /// Where no request is running, writes one and runs it in a task of its own; when it returns, asks again where it
    /// brought something and the end is still in view.
    private func ask<Events: TemplateEvents>(
        loadMore: @escaping @MainActor () async -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        guard !isRequesting else { return nil }
        isRequesting = true
        requests += 1
        countAsked = count
        events.loadMoreRequested(request: requests)
        return Task { [weak self] in
            await loadMore()
            guard let self else { return }
            isRequesting = false
            askAgain(loadMore: loadMore, events: events)
        }
    }
}

/// Placed after a template's last row or card, or before its oldest item: shows the system's progress indicator and
/// tells the template's pager when it comes into view and goes, and how many rows, cards or items the content holds,
/// so the pager asks for more.
struct TemplateLoadMore<Events: TemplateEvents>: View {
    let pager: TemplatePager
    /// How many rows, cards or items the content holds.
    let count: Int
    let loadMore: @MainActor () async -> Void

    @EnvironmentLog private var log

    var body: some View {
        ProgressView()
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
    }
}
