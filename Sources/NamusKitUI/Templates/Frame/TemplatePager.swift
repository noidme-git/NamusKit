import NamusKitCore
import SwiftUI

/// A template's requests for more: the one owner of when a template asks the app for more rows, cards or items.
///
/// The end of the content coming into view asks, each time it comes into view, unless a request is still running.
/// The pager runs the app's request in a task of its own, so neither a count that changes while it runs nor the end
/// going out of view cancels it or starts a second, and it asks again only once the request has returned. A request
/// that brought nothing asks again the next time the end comes into view, such as after a pull to refresh, so a
/// template never stops asking for good. While the end stays in view nothing more is asked: a page too short to push
/// the end out of view asks again when people scroll.
@MainActor
final class TemplatePager {
    /// How many requests the template made.
    private(set) var requests = 0
    /// Whether a request is running.
    private(set) var isRequesting = false

    /// The end of the content came into view: where no request is running, writes the request to `events` and runs
    /// the app's `loadMore` in a task of the pager's own, which it returns; while one runs, does nothing and returns
    /// nil. What the end's view calls as it appears, and what a test asks through.
    @discardableResult
    func endAppeared<Events: TemplateEvents>(
        loadMore: @escaping @MainActor () async -> Void,
        events: Events
    ) -> Task<Void, Never>? {
        guard !isRequesting else { return nil }
        isRequesting = true
        requests += 1
        events.loadMoreRequested(request: requests)
        return Task { [weak self] in
            await loadMore()
            self?.isRequesting = false
        }
    }
}

/// Placed after a template's last row or card, or before its oldest item: shows the system's progress indicator and,
/// each time it comes into view, asks the template's pager for more.
struct TemplateLoadMore<Events: TemplateEvents>: View {
    let pager: TemplatePager
    let loadMore: @MainActor () async -> Void

    @EnvironmentLog private var log

    var body: some View {
        ProgressView()
            .frame(maxWidth: .infinity)
            .onAppear {
                pager.endAppeared(loadMore: loadMore, events: Events(log: log))
            }
    }
}
