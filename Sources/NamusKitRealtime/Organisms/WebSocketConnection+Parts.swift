extension WebSocketConnection {
    /// An attempt to open and authenticate a socket, for a connection connecting or handing over.
    struct Attempt {
        let id: UInt64
        /// When the attempt started, on the connection's stopwatch: the network it went out on was the one in use then.
        let startedAt: Duration
        let task: Task<Void, Never>
    }

    /// An open socket, with the tasks that read it, check it, and close it once it has drained.
    struct Link {
        let id: UInt64
        let socket: any WebSocket
        /// When the attempt that opened the socket started.
        let startedAt: Duration
        /// When the socket opened, to tell a socket that held from one dropped at once.
        let openedAt: Duration
        /// The socket's traffic, which the heartbeat reads.
        let activity: SocketActivity
        let receiving: Task<Void, Never>
        var heartbeat: Task<Void, Never>?
        /// A one-off ping, as after a failed handover.
        var check: Task<Void, Never>?
        var drainTimer: Task<Void, Never>?

        /// Stops the tasks and closes the socket.
        func shutDown() {
            heartbeat?.cancel()
            check?.cancel()
            drainTimer?.cancel()
            receiving.cancel()
            socket.close()
        }
    }

    /// The message being written, and the socket it's written to.
    struct Write {
        let item: Outgoing
        let linkID: UInt64
        /// How the message fails if its write does, instead of going again on the next socket: set when the caller's
        /// task is cancelled, or the connection closes, while the write is going.
        var failsWith: RealtimeError?
    }

    /// A wait that ends in a call back to the connection, identified so that a wait replaced meanwhile is ignored.
    struct Scheduled {
        let id: UInt64
        let task: Task<Void, Never>
    }

    /// A wait the server asked for with `Retry-After`, which no shortcut to the next attempt may cut short.
    struct ServerWait {
        /// When the wait ends, on the connection's stopwatch.
        let until: Duration
        /// The refusal that asked for it.
        let error: RealtimeError
    }
}
