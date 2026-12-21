import NamusKitCore

/// What a photo slot grid writes to the log, under "ui.photo-slot-grid": each slot that adds tapped, with its kind, and
/// each action with the place of the photo it changed, never the photo, its identifier or its picture.
struct PhotoSlotGridEvents {
    /// The log category photo slot grids write under.
    static let category = "ui.photo-slot-grid"

    private let log: Log

    /// Events written to `log`, under the grid's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The slot that adds `kind` was tapped.
    func addTapped(kind: PhotoSlotGrid.Kind) {
        log.info("addTapped kind=\(name: kind)")
    }

    /// The photo at `slot` was removed.
    func removed(slot: Int) {
        log.info("removed slot=\(slot)")
    }

    /// The photo at `from` moved to `to`.
    func reordered(from origin: Int, to destination: Int) {
        log.info("reordered from=\(origin) to=\(destination)")
    }

    /// The photo at `slot` became the main one.
    func mainSet(slot: Int) {
        log.info("mainSet slot=\(slot)")
    }

    /// The photo at `slot` was hidden from others, or shown to them again.
    func privacyChanged(slot: Int, isConcealed: Bool) {
        log.info("privacyChanged slot=\(slot) isConcealed=\(isConcealed)")
    }

    /// The upload of the photo at `slot` was tried again.
    func retryTapped(slot: Int) {
        log.info("retryTapped slot=\(slot)")
    }

    /// The upload of the photo at `slot` failed.
    func uploadFailed(slot: Int) {
        log.warning("uploadFailed slot=\(slot)")
    }
}
