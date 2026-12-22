import NamusKitCore

/// What every template writes to the log, each under its own category: the phase it shows as it appears, changes and
/// goes, a failure shown, a pull to refresh, each request for more, one that failed and Try Again after it, and the
/// app's end row coming into view.
///
/// A template's events conform with their category and its own extra events; ``TemplateFrame`` writes these through
/// `logsShowing(_:as:)` and its refresh and load-more seams, so no template writes them itself. The entries carry the
/// phase's kind, never an offline phase's date, and never the app's words.
protocol TemplateEvents: ShowingEvents where Summary == ContentPhase.Kind {
    /// The category its entries carry, such as "ui.list-template".
    static var category: String { get }

    /// The log its entries go to, under ``category``.
    var log: Log { get }
}

extension TemplateEvents {
    /// The template appeared showing `phase`: at notice, and a warning too when it shows a failure.
    func appeared(_ phase: ContentPhase.Kind) {
        log.notice("appeared phase=\(name: phase)")
        if phase == .failed {
            failedShown()
        }
    }

    /// The phase the template shows changed to `phase`: at notice, and a warning too when it's a failure.
    func changed(_ phase: ContentPhase.Kind) {
        log.notice("phaseChanged phase=\(name: phase)")
        if phase == .failed {
            failedShown()
        }
    }

    /// The template went: its screen closed or was covered for good.
    func disappeared() {
        log.notice("disappeared")
    }

    /// The template shows the app's failure content: a warning, so a failure people saw stands out in the log.
    func failedShown() {
        log.warning("failedShown")
    }

    /// A person pulled to refresh, and the app's refresh starts.
    func refreshPulled() {
        log.info("refreshPulled")
    }

    /// The end of the content came into view and the template asked the app for more, the `request`th time since it
    /// appeared: a count of the template's own, since it holds no pages.
    func loadMoreRequested(request: Int) {
        log.debug("loadMoreRequested request=\(request)")
    }

    /// The app's `request`th request for more threw `error`: a warning, with what identifies the error, never its
    /// words, so a page people couldn't get stands out in the log.
    func pageFailed(request: Int, error: any Error) {
        log.warning("pageFailed request=\(request) error=\(error)")
    }

    /// People tapped Try Again after a request for more failed, and the template asks again.
    func retried() {
        log.info("retried")
    }

    /// The app's end row came into view: people reached the end of the content, with no more to ask for.
    func reachedEnd() {
        log.debug("reachedEnd")
    }
}
