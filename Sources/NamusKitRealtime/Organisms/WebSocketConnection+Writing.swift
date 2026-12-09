import NamusKitCore

extension WebSocketConnection {
    /// Puts a message in the queue, or turns it away: closed, cancelled, or over the queue's bound.
    func enqueue(_ item: Outgoing) {
        if case .closed(let reason) = state {
            note(.debug, "Turned a message away: the connection is closed (\(public: reason))")
            item.finish(.failure(reason))
            return
        }
        if Task.isCancelled {
            note(.debug, "Turned a message away: its task was cancelled")
            item.finish(.failure(.cancelled))
            return
        }
        let turnedAway = outbox.add(item)
        note(.debug, "Queued a message: \(outbox.count) waiting")
        if !turnedAway.isEmpty {
            note(.warning, "The send queue is full: \(turnedAway.count) message(s) turned away")
            for refused in turnedAway {
                refused.finish(.failure(.queueFull))
            }
        }
        pumpWrites()
    }

    /// Takes a cancelled message out of the queue, or marks it cancelled while it's being written, so a failed write
    /// doesn't put it back.
    func withdraw(_ id: UInt64) {
        if let item = outbox.remove(id: id) {
            note(.debug, "A cancelled message left the queue")
            item.finish(.failure(.cancelled))
        } else if write?.item.id == id, write?.failsWith == nil {
            note(.debug, "A message was cancelled while it was being written")
            write?.failsWith = .cancelled
        }
    }

    /// Writes the oldest waiting message to the open socket, unless a write is already going: one at a time, so they
    /// go in order.
    func pumpWrites() {
        guard write == nil, let link = active, let item = outbox.takeFirst() else {
            return
        }
        write = Write(item: item, linkID: link.id)
        let socket = link.socket
        let activity = link.activity
        activity.writeStarted(at: stopwatch.elapsed)
        Task { [weak self, stopwatch] in
            let result: Result<Void, RealtimeError>
            do throws(RealtimeError) {
                try await socket.send(item.message)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            let wentThrough = if case .success = result { true } else { false }
            activity.writeEnded(at: stopwatch.elapsed, wentThrough: wentThrough)
            guard let self else {
                item.finish(.failure(.stopped))
                return
            }
            await self.writeFinished(result)
        }
    }

    /// Settles the message just written: done; failed, when it was cancelled, the connection closed, or it has failed
    /// as often as allowed; or back at the front of the queue, for the next socket.
    func writeFinished(_ result: Result<Void, RealtimeError>) {
        guard let write else {
            return
        }
        self.write = nil
        switch result {
        case .success:
            note(.debug, "Wrote a message: \(outbox.count) waiting")
            write.item.finish(.success(()))
        case .failure(let error):
            var item = write.item
            item.failedWrites += 1
            if let failure = write.failsWith {
                note(.debug, "A write failed, and its message with it: \(public: failure)")
                item.finish(.failure(failure))
            } else if item.failedWrites >= max(1, configuration.maximumWriteAttempts) {
                note(.error, "A message failed \(item.failedWrites) write(s): \(public: error)")
                item.finish(.failure(error))
            } else {
                note(.warning, "A write failed (\(public: error)): the message goes again on the next socket")
                outbox.putBack(item)
            }
            linkFailed(write.linkID, error)
        }
        pumpWrites()
    }
}
