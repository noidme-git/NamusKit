import Foundation
import NamusKitCore

// How a share hands its updates to the sender: one at a time, in order, numbered as they're handed over. The share
// never waits here; it queues an update and goes on following the location.
extension LocationShare {
    /// What an update is for, which decides what happens when the sender returns from it.
    enum Role: Equatable {
        /// The first location of the start `attempt`: the share is on once it has gone.
        case first(attempt: Int)
        /// A later location: a move, a held move or a heartbeat.
        case location
        /// The end.
        case end
    }

    /// An update waiting to be handed to the sender.
    struct Outgoing {
        var content: Content
        /// What the update is, for logs: "first", "move", "held move", "heartbeat" or "end".
        var kind: StaticString
        var role: Role
    }

    /// The update the sender has now.
    struct InFlight {
        let task: Task<Void, Never>
        let role: Role
        /// Whether the share cancelled it, as it ended.
        var isCancelled = false
    }

    /// Queues an update to go after every one before it. A later location waiting behind the update on its way is
    /// replaced by a newer one, so a slow sender gets only the latest.
    func enqueue(_ content: Content, kind: StaticString, role: Role) {
        let outgoing = Outgoing(content: content, kind: kind, role: role)
        if role == .location, let last = waiting.indices.last, waiting[last].role == .location {
            waiting[last] = outgoing
            log.debug("Replaced a location waiting to go with a newer one")
        } else {
            waiting.append(outgoing)
        }
        if role == .end {
            isEndPending = true
        }
        sendNext()
    }

    /// Hands the next waiting update to the sender, unless one is on its way.
    func sendNext() {
        guard inFlight == nil, !waiting.isEmpty, let endDate else { return }
        let outgoing = waiting.removeFirst()
        let update = Update(sequence: nextSequence, content: outgoing.content, endDate: endDate, date: now())
        nextSequence += 1
        let task = Task { [sender] in
            let result: Result<Void, any Error>
            do {
                try await sender.send(update)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            self.sent(update, outgoing, result)
        }
        inFlight = InFlight(task: task, role: outgoing.role)
    }

    /// When the sender has returned from `update`.
    func sent(_ update: Update, _ outgoing: Outgoing, _ result: Result<Void, any Error>) {
        let wasCancelled = inFlight?.isCancelled ?? false
        inFlight = nil
        switch result {
        case .success:
            log.debug("Sent update \(update.sequence): \(public: outgoing.kind)")
        case .failure where wasCancelled:
            log.debug("Cancelled update \(update.sequence), the \(public: outgoing.kind): the share ended")
        case .failure(let error):
            let level: LogLevel = outgoing.role == .end ? .error : .warning
            log.write("Couldn't send update \(update.sequence), the \(public: outgoing.kind): \(error)", at: level)
        }
        switch outgoing.role {
        case .first(let attempt):
            let went = if case .success = result { true } else { false }
            firstUpdateWent(went, attempt: attempt)
        case .location:
            break
        case .end:
            isEndPending = false
            let waiters = endWaiters
            endWaiters = []
            for waiter in waiters {
                waiter.resume()
            }
        }
        sendNext()
    }

    /// Drops the locations waiting to go and cancels the one on its way, as the share ends: only the end matters now.
    func dropUpdatesBeforeTheEnd() {
        if !waiting.isEmpty {
            waiting.removeAll()
            log.debug("Dropped the location waiting to go: the share ended")
        }
        if var inFlight, inFlight.role != .end, !inFlight.isCancelled {
            inFlight.task.cancel()
            inFlight.isCancelled = true
            self.inFlight = inFlight
        }
    }

    /// Whether the end waits to go or is with the sender now.
    var isEndOnItsWay: Bool {
        inFlight?.role == .end || waiting.contains { $0.role == .end }
    }

    /// Returns once the end, if one is waiting to go or with the sender, has been handed over and the sender has
    /// returned; at once when none is.
    func waitForEnd() async {
        guard isEndPending else { return }
        await withCheckedContinuation { continuation in
            endWaiters.append(continuation)
        }
    }
}
