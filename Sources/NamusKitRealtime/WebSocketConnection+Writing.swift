extension WebSocketConnection {
    /// Puts a message in the queue, or turns it away: closed, cancelled, or over the queue's bound.
    func enqueue(_ item: Outgoing) {
        if case .closed(let reason) = state {
            item.finish(.failure(reason))
            return
        }
        if Task.isCancelled {
            item.finish(.failure(.cancelled))
            return
        }
        let turnedAway = outbox.add(item, isBounded: state != .open)
        if !turnedAway.isEmpty {
            note(.notice, "The queue is full: \(turnedAway.count) message(s) turned away")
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
            item.finish(.failure(.cancelled))
        } else if write?.item.id == id, write?.failsWith == nil {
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
        Task { [weak self] in
            let result: Result<Void, RealtimeError>
            do throws(RealtimeError) {
                try await socket.send(item.message)
                result = .success(())
            } catch {
                result = .failure(error)
            }
            guard let self else {
                item.finish(.failure(.stopped))
                return
            }
            await self.writeFinished(result)
        }
    }

    /// Settles the message just written: done, or back at the front of the queue when its socket failed.
    func writeFinished(_ result: Result<Void, RealtimeError>) {
        guard let write else {
            return
        }
        self.write = nil
        switch result {
        case .success:
            write.item.finish(.success(()))
        case .failure(let error):
            if let failure = write.failsWith {
                write.item.finish(.failure(failure))
            } else {
                outbox.putBack(write.item)
            }
            linkFailed(write.linkID, error)
        }
        pumpWrites()
    }
}
