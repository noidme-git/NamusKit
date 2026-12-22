import NamusKitCore

/// What a swatch picker writes to the log, under "ui.swatch-picker": each swatch a person chooses and a person
/// showing all, the choice as it changes, and a choice that's unavailable, by position. Never a name.
struct SwatchPickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.swatch-picker"

    /// Events written to `log`, under the swatch picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the swatch at `index`.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }

    /// A person showed every swatch.
    func showAll() {
        log.info("showAll")
    }

    /// The choice changed to the swatch at `index`, or none, by a person or the app; one that `isAvailable` false is
    /// written as such.
    func selection(index: Int?, isAvailable: Bool?) {
        if let index {
            log.debug("selection index=\(index)")
            if isAvailable == false {
                log.debug("unavailableChosen index=\(index)")
            }
        } else {
            log.debug("selection index=none")
        }
    }
}
