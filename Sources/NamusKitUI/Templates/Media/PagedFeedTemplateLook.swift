import NamusKitCore
import SwiftUI

/// A paged feed's rules, what VoiceOver hears of a page, and what its actions do: pure value code but
/// ``run(_:in:events:)``, which writes to the log.
enum PagedFeedTemplateLook {
    /// The place, from 0, of the page showing at `id` among `ids`: the first before people page, nil in an empty feed
    /// or for an item the feed no longer holds.
    static func index<ID: Hashable>(of id: ID?, in ids: [ID]) -> Int? {
        guard let id else {
            return ids.isEmpty ? nil : 0
        }
        return ids.firstIndex(of: id)
    }

    /// The fixed playback button's state: Pause while the page's video may play, Play while it may not.
    static func playback(mayPlay: Bool) -> PlaybackState {
        mayPlay ? .playing : .paused
    }

    /// What VoiceOver hears of a page: one element, the app's `label`, offering the app's `actions` by their names.
    static func page(label: Text, actions: [MenuAction]) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(label)),
            actions: actions.map { ViewAccessibility.NamedAction(.given($0.title), runs: $0.id) }
        )
    }

    /// Runs the action of `actions` with the identifier `id`, written to `events` first by its place; nothing where
    /// the page no longer offers it, so a page whose actions changed never runs one in place of another.
    @MainActor
    static func run(_ id: MenuAction.ID, in actions: [MenuAction], events: PagedFeedTemplateEvents) {
        actions.run(id) { events.menuItemChosen(index: $0) }
    }
}

/// What a paged feed writes to the log, under "ui.paged-feed-template": the entries every template writes, each page
/// it settles on, a page's action chosen through VoiceOver, the pinned sheet opened, and the sound turned off or on.
struct PagedFeedTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.paged-feed-template"

    let log: Log

    /// Events written to `log`, under the paged feed's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The feed settled on the page at `index`, from 0.
    func page(_ index: Int) {
        log.debug("page index=\(index)")
    }

    /// A person chose the action at `index`, from 0, among a page's, as VoiceOver offers them by their names.
    func menuItemChosen(index: Int) {
        log.info("menuItemChosen index=\(index)")
    }

    /// The app opened the pinned sheet of the item at `index`, from 0.
    func pinnedOpened(_ index: Int) {
        log.info("pinnedOpened index=\(index)")
    }

    /// A person turned the sound off, `isOn` true, or on again.
    func muted(_ isOn: Bool) {
        log.info("muted isOn=\(isOn)")
    }
}
