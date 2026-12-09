import Foundation
import NamusKitCore
import NamusKitPlaces
import Synchronization

/// The sender a live location model gives each of its shares: it hands every update to the app's delivery with the
/// share's identifier and recipient, notes the sequence number the next update takes, and, while the person extends
/// the share, holds back the end of the share being replaced, so the recipient never sees it end.
///
/// One relay serves a share and every share that extends it, so their updates are numbered as one.
final class ShareRelay: LocationSender {
    private struct State {
        var nextSequence: Int
        var holdsEnd = false
        var heldEnd: LocationShare.Update?
    }

    let shareID: UUID
    let recipient: String
    private let delivery: any LocationShareDelivery
    private let journal: ShareJournal
    private let log: Log
    private let state: Mutex<State>

    /// Creates a relay.
    ///
    /// - Parameters:
    ///   - shareID: The share its updates belong to.
    ///   - recipient: Who they're for.
    ///   - nextSequence: The sequence number of the first update it expects.
    ///   - delivery: The app's way of sending them.
    ///   - journal: Where it notes the next sequence number, to carry the share on after a relaunch.
    ///   - log: The model's log.
    init(
        shareID: UUID,
        recipient: String,
        nextSequence: Int,
        delivery: any LocationShareDelivery,
        journal: ShareJournal,
        log: Log
    ) {
        self.shareID = shareID
        self.recipient = recipient
        self.delivery = delivery
        self.journal = journal
        self.log = log
        state = Mutex(State(nextSequence: nextSequence))
    }

    /// The sequence number a share that carries this one on starts at: one more than any update seen.
    var nextSequence: Int {
        state.withLock { $0.nextSequence }
    }

    /// Holds back the end that comes next, instead of handing it to the delivery: the share it ends is being replaced
    /// by a longer one.
    func holdEnd() {
        state.withLock { $0.holdsEnd = true }
    }

    /// Hands ends to the delivery again, and says whether one came while they were held back: false when the share had
    /// ended before, and its end went.
    func stopHoldingEnd() -> Bool {
        state.withLock { state in
            state.holdsEnd = false
            return state.heldEnd != nil
        }
    }

    /// Forgets the end held back: the longer share is on.
    func discardHeldEnd() {
        let held = state.withLock { state in
            defer { state.heldEnd = nil }
            return state.heldEnd
        }
        if let held {
            log.debug("Dropped the held end of share \(redacted: shareID): update \(held.sequence) never goes")
        }
    }

    /// Hands the end held back to the delivery after all: the longer share didn't start, so the recipient learns the
    /// share is over.
    func sendHeldEnd() async {
        let held = state.withLock { state in
            defer { state.heldEnd = nil }
            return state.heldEnd
        }
        guard let held else { return }
        log.notice("Sending the held end of share \(redacted: shareID): its extension didn't start")
        do {
            try await delivery.send(held, in: shareID, to: recipient)
        } catch {
            log.error("Couldn't hand the end of share \(redacted: shareID) to the delivery: \(error)")
        }
    }

    // MARK: LocationSender

    func send(_ update: LocationShare.Update) async throws {
        let isHeld = state.withLock { state in
            state.nextSequence = max(state.nextSequence, update.sequence + 1)
            guard state.holdsEnd, case .ended = update.content else { return false }
            state.heldEnd = update
            return true
        }
        journal.recordNextSequence(update.sequence + 1, for: shareID)
        if isHeld {
            log.debug("Held back update \(update.sequence) of share \(redacted: shareID), its end: it's being extended")
            return
        }
        let kind = if case .ended = update.content { "end" } else { "location" }
        do {
            try await delivery.send(update, in: shareID, to: recipient)
        } catch is CancellationError {
            log.debug("Update \(update.sequence) of share \(redacted: shareID) was cancelled on its way")
            throw CancellationError()
        } catch {
            let sequence = update.sequence
            log.warning("Couldn't hand \(public: kind) update \(sequence) of share \(redacted: shareID): \(error)")
            throw error
        }
        log.debug("Handed \(public: kind) update \(update.sequence) of share \(redacted: shareID) to the delivery")
    }
}
