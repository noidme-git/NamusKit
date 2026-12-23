import NamusKitCore

/// What a story viewer writes to the log, under "ui.story-viewer": the story and the item it shows, each move a person
/// makes and how, each item that plays out, pausing, and closing and why. Never a name, an identifier or a date.
struct StoryViewerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.story-viewer"

    /// Events written to `log`, under the viewer's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The story at `index` among the viewer's came to show.
    func storyShown(index: Int) {
        log.notice("storyShown index=\(index)")
    }

    /// The item at `index` of `count` came to show, whoever moved it there.
    func item(index: Int, count: Int) {
        log.debug("item index=\(index) count=\(count)")
    }

    /// A person moved on to the next item, by a tap or VoiceOver's action.
    func advanced(source: ActionSource) {
        log.info("advanced source=\(name: source)")
    }

    /// A person went back to the item before, by a tap or VoiceOver's action.
    func wentBack(source: ActionSource) {
        log.info("wentBack source=\(name: source)")
    }

    /// A person swiped to another story.
    func storySwiped(_ swipe: StoryViewerLook.Swipe) {
        log.info("storySwiped direction=\(name: swipe)")
    }

    /// The item showing played to its end, and the viewer moved on by itself.
    func playedOut() {
        log.debug("playedOut")
    }

    /// The viewer told the app it's paused, `isPaused`, as nothing moves on, or that it plays on.
    func paused(_ isPaused: Bool) {
        log.debug("paused isOn=\(isPaused)")
    }

    /// The viewer closed, for `reason`.
    func dismissed(_ reason: StoryViewerLook.DismissReason) {
        log.notice("dismissed reason=\(name: reason)")
    }
}
