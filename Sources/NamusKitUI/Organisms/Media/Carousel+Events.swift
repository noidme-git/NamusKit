import NamusKitCore

/// What a carousel writes to the log, under "ui.carousel": each page it comes to rest on, and each page a person
/// swiped to; where it moves on by itself, each change in whether it does, and each Pause and Play. Page indexes only,
/// never what's on them.
struct CarouselEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.carousel"

    /// Events written to `log`, under the carousel's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The carousel came to rest on `page`.
    func settled(page: Int) {
        log.debug("settled page=\(page)")
    }

    /// A person swiped to `page`.
    func swiped(page: Int) {
        log.info("swiped page=\(page)")
    }

    /// Whether the pages move on by themselves changed, as the carousel shows: on, or off with why, the person's stop
    /// or a setting, never which setting, since the accessibility settings say something about a person's health.
    func autoAdvance(_ advance: CarouselAdvance) {
        switch advance {
        case .playing:
            log.debug("autoAdvance isOn=true")
        case .stopped(let stop):
            log.debug("autoAdvance isOn=false reason=\(name: stop)")
        case .still:
            log.debug("autoAdvance isOn=false reason=settings")
        }
    }

    /// A person paused the pages.
    func paused() {
        log.info("paused")
    }

    /// A person played the pages again.
    func played() {
        log.info("played")
    }
}
