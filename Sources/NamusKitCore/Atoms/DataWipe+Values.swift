// The values a wipe is made of and reports: its phases, steps, failures, the rule for withdraw steps, and the report.
extension DataWipe {
    /// When a step runs, relative to the others.
    public enum Phase: Sendable, Comparable, CaseIterable {
        /// Asks servers to delete what the app put there, such as posts, an account or a device's registration, while
        /// the keys and the network that doing so needs still work.
        case withdraw
        /// Stops work that could write or send new data while the wipe runs: calls, uploads, recordings, timers.
        case stop
        /// Erases data: databases, files, caches, and copies kept on servers.
        case erase
        /// Erases what earlier steps may still need: keys and credentials, settings, and the log itself.
        case finish
    }

    /// One thing a wipe withdraws, stops or erases.
    ///
    /// A step must be safe to run again: a resumed wipe runs again the steps that hadn't finished, and every new wipe
    /// runs them all.
    public struct Step: Registry.Unreplaceable {
        /// A name for the step, such as "messages", that reports and the journal use.
        ///
        /// Steps may share one, as two stores of one kit do when the kit names its step: a ``Registry`` keeps them
        /// both, each runs, the report names it once for each, and while either hasn't finished, a resumed wipe runs
        /// both again.
        public let id: String
        /// When the step runs, relative to the others.
        public let phase: Phase
        /// How long the wipe waits for the step, from when it starts the step, before giving up on it; or nil to wait
        /// until it returns.
        public let timeLimit: Duration?
        /// The work.
        let action: @Sendable () async throws -> Void

        /// Creates a step.
        ///
        /// - Parameters:
        ///   - id: A name for the step, such as "messages", that reports and the journal use.
        ///   - phase: When the step runs; ``Phase/erase`` by default.
        ///   - timeLimit: How long the wipe waits for the step before cancelling it and going on, or nil, the default,
        ///     to wait until it returns. Give one to a step that waits on something that may not answer, such as
        ///     another part of the app or a server. A step that erases what's on the device needs none: the wipe can't
        ///     stop a step it gives up on, so it would go on erasing while the app carries on.
        ///   - action: The work. Throw when it didn't finish, so the wipe stays pending and runs it again. Stop when
        ///     cancelled: a step past its time limit runs alongside the steps after it.
        public init(
            _ id: String,
            phase: Phase = .erase,
            timeLimit: Duration? = nil,
            action: @escaping @Sendable () async throws -> Void
        ) {
            self.id = id
            self.phase = phase
            self.timeLimit = timeLimit
            self.action = action
        }
    }

    /// A step that failed, and what it threw: ``CoreError/timedOut`` for a step that ran past its time limit.
    public struct Failure: Sendable {
        /// The ID of the step that failed.
        public let stepID: String
        /// The phase of the step that failed. A failure in ``Phase/withdraw`` means the wipe erased nothing, as
        /// ``WithdrawRule/mustSucceed`` says: the app may offer to try again, or to erase anyway.
        public let phase: Phase
        /// What the step threw.
        public let error: any Error
    }

    /// What a wipe does when a withdraw step fails, or runs past its time limit.
    ///
    /// A withdraw step usually needs what later phases erase: the keys to sign a request to delete the person's posts,
    /// say, and the work that sends it. So by default a wipe whose withdraw step fails erases nothing and stays
    /// pending, and the next ``DataWipe/resume()`` tries the failed withdraw steps again before anything else. When the
    /// servers can't be reached and the person still wants the device erased, the app asks for ``skipFailed``, in
    /// words of its own.
    public enum WithdrawRule: Sendable {
        /// When a withdraw step fails, the wipe runs the other withdraw steps and stops there: it erases nothing,
        /// reports the failure, and stays pending. The default.
        case mustSucceed
        /// The wipe goes on without the withdraw steps that fail and erases everything. The report names them in
        /// ``Report/skippedWithdrawals``, and no resumed wipe runs them again.
        case skipFailed
    }

    /// What a wipe did.
    public struct Report: Sendable {
        /// The IDs of the steps that succeeded, in the order they ran.
        public let succeeded: [String]
        /// The steps that failed, in the order they ran.
        public let failures: [Failure]
        /// The IDs of the withdraw steps that failed and that the wipe went on without, as ``WithdrawRule/skipFailed``
        /// asks, in the order they ran: what servers may still keep. Empty when withdrawals must succeed.
        public let skippedWithdrawals: [String]

        /// Whether every step that ran succeeded, or was a withdraw step the wipe was asked to skip, so no wipe is
        /// pending.
        public var isComplete: Bool {
            failures.isEmpty
        }
    }
}

extension DataWipe.Phase {
    /// The phase's name, for the log.
    var name: String {
        switch self {
        case .withdraw: "withdraw"
        case .stop: "stop"
        case .erase: "erase"
        case .finish: "finish"
        }
    }
}
