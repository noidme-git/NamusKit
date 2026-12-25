import Foundation
import NamusKitCore
import NamusKitNostr
import Synchronization

/// The dates of the writes a service made at each address, which date its next write there by Core's `VersionDating`
/// rules, so each takes effect after the one before however soon it follows: a lock-guarded box like the events made,
/// as the transport dates each event when it makes it, off the service's actor.
///
/// It keeps them in memory, so the order holds for the writes made while the service runs: after a relaunch it dates
/// by the clock again, which a burst of writes at one address can have run a few seconds ahead of.
final class AddressDates: Sendable {
    private let dates = Mutex(VersionDates<Event.Address>())

    /// The date of the write `event` makes at `date`, which is then the last write at its addresses: a new version's
    /// after the last write at its address; a deletion's no earlier than the last version at the addresses it names;
    /// and `date` for a post that has no address, or a deletion that names none.
    func date(of event: UnsignedEvent, madeAt date: Date) -> Date {
        if let targets = event.deletionTargets {
            return dates.withLock { $0.deletion(at: targets.addresses, madeAt: date) }
        }
        guard let address = event.address else { return date }
        return dates.withLock { $0.version(at: address, madeAt: date) }
    }
}
