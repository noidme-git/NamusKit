import NamusKitCore
import SwiftUI

/// What a number pad writes to the log, under "ui.number-pad": how many digits are entered, a delete, a tap on the
/// biometrics key, the code completed, a refused code, and the keys locking and coming back. Never the digits.
struct NumberPadEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.number-pad"

    /// Events written to `log`, under the pad's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// `count` digits are entered.
    func entered(count: Int) {
        log.debug("entered count=\(count)")
    }

    /// A person tapped delete.
    func deleteTapped() {
        log.info("deleteTapped")
    }

    /// A person tapped the biometrics key.
    func biometricsTapped() {
        log.info("biometricsTapped")
    }

    /// The code reached its length.
    func completed() {
        log.info("completed")
    }

    /// The app refused the code.
    func rejected() {
        log.warning("rejected")
    }

    /// The keys locked after too many attempts, or came back, as `isLocked` says.
    func lockChanged(isLocked: Bool) {
        log.debug("lockChanged isLocked=\(isLocked)")
    }
}
