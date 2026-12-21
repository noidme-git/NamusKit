import NamusKitCore

/// What an address card writes to the log, under "ui.address-card": a person asking to edit or delete it, or choosing
/// one of the app's items, by its place in the menu. Never the address, its instructions, or an item's words or
/// identifier. The group it's chosen in writes the choice.
struct AddressCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.address-card"

    /// Events written to `log`, under the address card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person asked to edit the address.
    func editTapped() {
        log.info("editTapped")
    }

    /// A person asked to delete the address.
    func deleteTapped() {
        log.info("deleteTapped")
    }

    /// A person chose the app's item at `index` in the menu, from 0 after Edit and Delete.
    func menuItemChosen(index: Int) {
        log.info("menuItemChosen index=\(index)")
    }
}
