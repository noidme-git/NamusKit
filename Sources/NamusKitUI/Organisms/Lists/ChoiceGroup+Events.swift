import NamusKitCore

/// What a choice group writes to the log, under "ui.choice-group": each row a person chooses or clears, by position;
/// the selection as it changes, as a redacted identifier or a count; and each disabled row as it shows, by position.
/// Never a row's words, its reason, or an identifier in the clear.
struct ChoiceGroupEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.choice-group"

    /// Events written to `log`, under the choice group's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the row at `index`.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }

    /// A person cleared the row at `index`, where several may be chosen.
    func cleared(index: Int) {
        log.info("cleared index=\(index)")
    }

    /// The selection changed to `chosen`, by a person or by the app: the one identifier, redacted, or none; or, where
    /// several may be chosen, how many.
    func selection<ID: Hashable>(_ chosen: Set<ID>, allowsMultiple: Bool) {
        if allowsMultiple {
            log.debug("selection count=\(chosen.count)")
        } else if let id = chosen.first {
            log.debug("selection id=\(redacted: String(describing: id))")
        } else {
            log.debug("selection id=none")
        }
    }

    /// The row at `index` shows as disabled, with the app's reason, which isn't written.
    func disabledShown(index: Int) {
        log.debug("disabledShown index=\(index)")
    }
}
