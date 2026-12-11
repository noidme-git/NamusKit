import Foundation
import NamusKitCore
import NamusKitPlaces
import Synchronization

/// The `LocationSender` a live location model gives each of its shares: it hands every update to the app's
/// ``LiveShareSender`` with the share's identifier and recipient, keeps the sequence number the next update takes, and,
/// while the person extends the share, holds back the end of the share being replaced, so the recipient never sees it
/// end.
///
/// One relay serves a share and every share that extends it, so their updates are numbered as one. It notes the next
/// sequence number in the journal only every ``SavedShares/sequenceReserve`` updates, not at each, and a share carried
/// on after a relaunch starts that many past the number noted, so it never reuses one that went.
final class ShareRelay: LocationSender {
    private struct State {
        var nextSequence: Int
        /// The next sequence number as the journal last noted it.
        var notedSequence: Int
        var holdsEnd = false
        var heldEnd: LocationShare.Update?
        /// Whether an end went to the app's sender: the recipient knows the share is over.
        var hasSentEnd = false
    }

    let shareID: UUID
    let recipient: String
    private let sender: any LiveShareSender
    private let journal: ShareJournal
    private let log: Log
    private let state: Mutex<State>

    /// Creates a relay.
    ///
    /// - Parameters:
    ///   - shareID: The share its updates belong to.
    ///   - recipient: Who they're for.
    ///   - nextSequence: The sequence number of the first update it expects, as the journal has it.
    ///   - sender: The app's way of sending them.
    ///   - journal: Where it notes the next sequence number, to carry the share on after a relaunch.
    ///   - log: The model's log.
    init(
        shareID: UUID,
        recipient: String,
        nextSequence: Int,
        sender: any LiveShareSender,
        journal: ShareJournal,
        log: Log
    ) {
        self.shareID = shareID
        self.recipient = recipient
        self.sender = sender
        self.journal = journal
        self.log = log
        state = Mutex(State(nextSequence: nextSequence, notedSequence: nextSequence))
    }

    /// The sequence number a share that carries this one on starts at: one more than any update seen.
    var nextSequence: Int {
        state.withLock { $0.nextSequence }
    }

    /// Holds back the end that comes next, instead of handing it to the app's sender: the share it ends is being
    /// replaced by a longer one.
    func holdEnd() {
        state.withLock { $0.holdsEnd = true }
    }

    /// Hands ends to the app's sender again, and says whether one came while they were held back: false when the share
    /// had ended before, and its end went.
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

    /// Hands the end held back to the app's sender after all, saying `reason`: the longer share didn't start, so the
    /// recipient learns the share is over, and why. Does nothing, but log it, when the longer share sent an end of its
    /// own.
    func sendHeldEnd(as reason: LocationShare.EndReason) async {
        let (held, hasSentEnd) = state.withLock { state in
            defer { state.heldEnd = nil }
            return (state.heldEnd, state.hasSentEnd)
        }
        guard var held else { return }
        guard !hasSentEnd else {
            log.debug("Dropped the held end of share \(redacted: shareID): the longer share sent its own")
            return
        }
        held.content = .ended(reason)
        log.notice("Sending the held end of share \(redacted: shareID): its extension didn't start")
        await deliverEnd(held)
    }

    /// Tells the recipient the share is over, for `reason`, without a share running: for one carried on after a
    /// relaunch that couldn't start again. The end takes the next sequence number. Does nothing, but log it, when the
    /// share sent an end of its own.
    func sendEnd(_ reason: LocationShare.EndReason, endDate: Date, at date: Date) async {
        let update = state.withLock { state -> LocationShare.Update? in
            guard !state.hasSentEnd else { return nil }
            defer { state.nextSequence += 1 }
            return LocationShare.Update(
                sequence: state.nextSequence,
                content: .ended(reason),
                endDate: endDate,
                date: date
            )
        }
        guard let update else {
            log.debug("Didn't send another end of share \(redacted: shareID): it sent its own")
            return
        }
        log.notice("Sending the end of share \(redacted: shareID): \(public: reason.rawValue); it didn't carry on")
        await deliverEnd(update)
    }

    private func deliverEnd(_ end: LocationShare.Update) async {
        do {
            try await sender.send(end, in: shareID, to: recipient)
            state.withLock { $0.hasSentEnd = true }
        } catch {
            log.error("Couldn't hand the end of share \(redacted: shareID) to the app's sender: \(error)")
        }
    }

    // MARK: LocationSender

    func send(_ update: LocationShare.Update) async throws {
        let isEnd = if case .ended = update.content { true } else { false }
        let (isHeld, noted) = state.withLock { state in
            state.nextSequence = max(state.nextSequence, update.sequence + 1)
            var noted: Int?
            if state.nextSequence - state.notedSequence >= SavedShares.sequenceReserve {
                state.notedSequence = state.nextSequence
                noted = state.nextSequence
            }
            guard state.holdsEnd, isEnd else { return (false, noted) }
            state.heldEnd = update
            return (true, noted)
        }
        if let noted {
            journal.recordNextSequence(noted, for: shareID)
        }
        if isHeld {
            log.debug("Held back update \(update.sequence) of share \(redacted: shareID), its end: it's being extended")
            return
        }
        let kind = isEnd ? "end" : "location"
        do {
            try await sender.send(update, in: shareID, to: recipient)
        } catch is CancellationError {
            log.debug("Update \(update.sequence) of share \(redacted: shareID) was cancelled on its way")
            throw CancellationError()
        } catch {
            let sequence = update.sequence
            log.warning("Couldn't hand \(public: kind) update \(sequence) of share \(redacted: shareID): \(error)")
            throw error
        }
        if isEnd {
            state.withLock { $0.hasSentEnd = true }
        }
        log.debug("Handed \(public: kind) update \(update.sequence) of share \(redacted: shareID) to the app's sender")
    }
}
