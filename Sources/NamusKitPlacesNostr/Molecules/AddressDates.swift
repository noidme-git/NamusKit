import Foundation
import NamusKitCore
import NamusKitNostr
import Synchronization

/// The dates of the writes a service made at each address, which date its next write there by Core's `VersionDating`
/// rules, so each takes effect after the one before however soon it follows: a lock-guarded box like the events made,
/// as the transport makes each event when it sends it, off the service's actor.
///
/// It dates each event it's given and mines it when a relay asks for proof of work, which moves the event's date on
/// by the time mining takes, so the date the event goes out with is the one it keeps. An event made again within a
/// send counts the one made before it as a write, as a relay may hold that one: a version made again is dated after
/// it, and replaces it.
///
/// It keeps them in memory, so the order holds for the writes made while the service runs: after a relaunch it dates
/// by the clock again, which a burst of writes at one address can have run a few seconds ahead of.
final class AddressDates: Sendable {
    private let dates = Mutex(VersionDates<Event.Address>())

    /// The event `draft` says, for a write made at `date`: dated after the writes before it at its addresses, and
    /// mined to `work` on `clock` when a relay asked for it, its date once mined then the last write there.
    func event(
        for draft: UnsignedEvent,
        madeAt date: Date,
        minedTo work: ProofOfWork?,
        on clock: some Clock<Duration>
    ) async -> UnsignedEvent {
        var event = draft
        event.createdAt = self.date(of: draft, madeAt: date)
        guard let work else { return event }
        let mined = await work.mine(event, clock: clock)
        record(mined)
        return mined
    }

    /// The date of the write `event` makes at `date`, which is then the last write at its addresses: a new version's
    /// after the last write at its address; a deletion's no earlier than the last version at the addresses it names;
    /// and `date` for a post that has no address, or a deletion that names none.
    private func date(of event: UnsignedEvent, madeAt date: Date) -> Date {
        if let targets = event.deletionTargets {
            return dates.withLock { $0.deletion(at: targets.addresses, madeAt: date) }
        }
        guard let address = event.address else { return date }
        return dates.withLock { $0.version(at: address, madeAt: date) }
    }

    /// Records the date `mined` goes out with, later than ``date(of:madeAt:)`` gave it, as the last write at its
    /// address, or at each address a deletion names, unless one there is later.
    private func record(_ mined: UnsignedEvent) {
        let addresses = mined.deletionTargets?.addresses ?? Set(mined.address.map { [$0] } ?? [])
        dates.withLock { $0.record(mined.createdAt, at: addresses) }
    }
}
