import NamusKitCore

/// What a chip group writes to the log, under "ui.chip-group": each option a person turns on or off, by position, how
/// many are chosen, and a tap refused at the limit. Never an option's title or identifier.
struct ChipGroupEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.chip-group"

    /// Events written to `log`, under the chip group's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person turned the option at `index` on or off.
    func toggled(index: Int, isOn: Bool) {
        log.info("chipToggled index=\(index) isOn=\(isOn)")
    }

    /// How many are chosen changed to `count`, by a person or by the app.
    func selectionCount(_ count: Int) {
        log.debug("selectionCount count=\(count)")
    }

    /// A tap was refused: `limit` are already chosen.
    func limitReached(_ limit: Int) {
        log.warning("limitReached limit=\(limit)")
    }
}
