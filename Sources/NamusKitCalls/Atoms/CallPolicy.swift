extension CallCenter {
    /// What happens when a call comes in, or the person starts one, while another call is under way.
    ///
    /// Whatever the choice, one call at a time is active: the others are on hold or ended. Match the system's
    /// limits to it: with CallKit, allow one call group for ``off`` and two for the others.
    public enum CallWaiting: Sendable, Hashable {
        /// One call at a time. A call that comes in during another is turned away as ``CallEndReason/busy``, and
        /// starting a call during another throws ``CallError/busy``.
        case off
        /// A call that comes in during another rings. Answering it puts the other on hold; so does starting a call.
        /// Resuming a held call puts the active one on hold, so the person can switch between two.
        case holdActiveCall
        /// A call that comes in during another rings. Answering it ends the other; so does starting a call.
        case endActiveCall
    }

    /// The center's time limits, and what it does with a second call.
    ///
    /// With call waiting, the center keeps at most two calls, and one ringing at a time: a call that comes in while
    /// one rings, or while two are under way, is turned away as busy, and starting one then throws
    /// ``CallError/busy``.
    ///
    /// ```swift
    /// // Ring for a minute either way, and let a second call put the first on hold.
    /// let policy = CallCenter.Policy(incomingRingTimeout: .seconds(60), callWaiting: .holdActiveCall)
    /// ```
    public struct Policy: Sendable, Hashable {
        /// How long this device's call rings before it ends as ``CallEndReason/unanswered``.
        ///
        /// Make it a little longer than ``incomingRingTimeout``, so the other side, which may start ringing late
        /// when a push wakes it, gives up first and the caller hears that nobody answered.
        public var outgoingRingTimeout: Duration
        /// How long a call rings here before it ends as ``CallEndReason/unanswered``.
        public var incomingRingTimeout: Duration
        /// How long an answered call may take to connect before it ends as ``CallEndReason/couldNotConnect``.
        public var connectTimeout: Duration
        /// How long a call that lost its connection may take to get it back before it ends as
        /// ``CallEndReason/connectionLost``. A call on hold waits however long it's held, and its time starts again
        /// as it's resumed.
        public var reconnectTimeout: Duration
        /// What happens with a call that comes in, or starts, during another.
        public var callWaiting: CallWaiting

        /// Creates a policy.
        public init(
            outgoingRingTimeout: Duration = .seconds(60),
            incomingRingTimeout: Duration = .seconds(45),
            connectTimeout: Duration = .seconds(45),
            reconnectTimeout: Duration = .seconds(30),
            callWaiting: CallWaiting = .off
        ) {
            self.outgoingRingTimeout = outgoingRingTimeout
            self.incomingRingTimeout = incomingRingTimeout
            self.connectTimeout = connectTimeout
            self.reconnectTimeout = reconnectTimeout
            self.callWaiting = callWaiting
        }

        /// Rings for a minute out and 45 seconds in, gives a call 45 seconds to connect and 30 to reconnect, and
        /// takes one call at a time.
        public static let standard = Policy()

        /// The policy's time limits and call waiting, for logs.
        var logDescription: String {
            """
            rings \(outgoingRingTimeout) out and \(incomingRingTimeout) in, connects in \(connectTimeout), \
            reconnects in \(reconnectTimeout), call waiting \(callWaiting.logName)
            """
        }
    }
}

extension CallCenter.CallWaiting {
    /// The choice's name, for logs.
    var logName: String {
        switch self {
        case .off: "off"
        case .holdActiveCall: "holdActiveCall"
        case .endActiveCall: "endActiveCall"
        }
    }
}
