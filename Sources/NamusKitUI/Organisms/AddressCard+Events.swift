import NamusKitCore

/// What an address card writes to the log, under "ui.address-card": a person choosing it, with its identifier
/// redacted, and asking to edit or delete it. Never the address.
struct AddressCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.address-card"

    /// Events written to `log`, under the address card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the address `id`.
    func selected(id: String) {
        log.info("selected id=\(redacted: id)")
    }

    /// A person asked to edit the address.
    func editTapped() {
        log.info("editTapped")
    }

    /// A person asked to delete the address.
    func deleteTapped() {
        log.info("deleteTapped")
    }
}
