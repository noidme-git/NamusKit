import NamusKitCore
import SwiftUI

/// What a media viewer shows, offers and says, and what its taps and closings do: pure value code, and the seams its
/// views go through.
enum MediaViewerLook {
    /// What VoiceOver's escape asks of the viewer.
    enum Action: Hashable, Sendable {
        /// Close.
        case dismiss
    }

    /// How a person closed the viewer.
    enum DismissReason: Hashable, Sendable, CaseIterable {
        /// Its X button.
        case closeButton
        /// The picture: a swipe down on it, or VoiceOver's escape while it's the element in focus.
        case picture
        /// VoiceOver's escape anywhere else in the viewer.
        case escape
    }

    /// "Photos and videos": VoiceOver's name for the viewer's pages.
    static var titleWords: LocalizedStringResource {
        LocalizedStringResource(
            "Photos and videos",
            bundle: #bundle,
            comment: "VoiceOver's name for the photos and videos a person swipes through one at a time, full screen."
        )
    }

    /// What VoiceOver hears of the viewer: a container, which its escape closes.
    static let accessibility = ViewAccessibility(
        element: .container,
        escape: ViewAccessibility.ActionValue(Action.dismiss)
    )

    /// What VoiceOver hears of who sent an item and when: one element.
    static let detailsAccessibility = ViewAccessibility(element: .combined)

    /// What VoiceOver hears of a view-once item's mark: its words, once.
    static let viewOnceAccessibility = ViewAccessibility(element: .combined)

    /// The items the pages hold while the one at `selection` shows: that one alone where it's seen only once, so no
    /// other is a swipe away, else every item. A selection outside the items shows the nearest end.
    static func pages(_ items: [MediaViewerItem], showing selection: Int) -> [MediaViewerItem] {
        guard !items.isEmpty else { return [] }
        let shown = items[CarouselLook.shown(selection, count: items.count)]
        return shown.access == .viewOnce ? [shown] : items
    }

    /// Whether an action of `kind` is offered on an item with `access`: one that takes the item out of the app, only
    /// on an open item.
    static func offers(_ kind: MediaViewerAction.Kind, on access: MediaViewerItem.Access) -> Bool {
        access == .open || !kind.takesItemOut
    }

    /// Whether the bars show: as a person left them, and always while VoiceOver or Switch Control runs, which need them
    /// on screen to reach them.
    static func showsChrome(_ isShown: Bool, assistiveTechnologyRuns: Bool) -> Bool {
        isShown || assistiveTechnologyRuns
    }

    /// What a tap on the media does: hides the bars or shows them again, and writes it; nothing while VoiceOver or
    /// Switch Control runs.
    static func toggleChrome(_ isShown: Binding<Bool>, assistiveTechnologyRuns: Bool, events: MediaViewerEvents) {
        guard !assistiveTechnologyRuns else { return }
        isShown.wrappedValue.toggle()
        events.chromeToggled(isShown: isShown.wrappedValue)
    }

    /// What a tap on `action` does, for the item at `index`: writes its kind, then runs it.
    static func tap(_ action: MediaViewerAction, index: Int, events: MediaViewerEvents) {
        events.actionTapped(action.kind, index: index)
        action.perform(index)
    }

    /// What closing does: writes how a person closed the viewer, then `onDismiss` runs.
    static func dismiss(_ reason: DismissReason, events: MediaViewerEvents, onDismiss: () -> Void) {
        events.dismissed(reason)
        onDismiss()
    }
}

/// A media viewer's lengths: its tokens over the theme's.
struct MediaViewerMetrics: Hashable {
    /// The padding inside its bars.
    let padding: CGFloat
    /// The space between the parts of a bar.
    let spacing: CGFloat

    /// The metrics of a media viewer with `tokens` in `theme`.
    init(_ tokens: MediaViewerTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}

/// What a media viewer writes to the log, under "ui.media-viewer": that it showed, each page it rests on, the bars
/// hidden and shown, each action tapped, by its kind, and how it closed. Positions and kinds only, never an item's
/// words, its identifier or what it shows.
struct MediaViewerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.media-viewer"

    /// Events written to `log`, under the media viewer's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The viewer showed, on the item at `index` of `count`.
    func shown(index: Int, count: Int) {
        log.notice("shown index=\(index) count=\(count)")
    }

    /// The pages came to rest on the item at `index`.
    func page(index: Int) {
        log.debug("page index=\(index)")
    }

    /// A tap hid the bars, or showed them again.
    func chromeToggled(isShown: Bool) {
        log.info("chromeToggled shown=\(isShown)")
    }

    /// A person tapped an action of `kind` on the item at `index`.
    func actionTapped(_ kind: MediaViewerAction.Kind, index: Int) {
        log.info("actionTapped kind=\(name: kind) index=\(index)")
    }

    /// A person closed the viewer, as `reason` says.
    func dismissed(_ reason: MediaViewerLook.DismissReason) {
        log.notice("dismissed reason=\(name: reason)")
    }
}
