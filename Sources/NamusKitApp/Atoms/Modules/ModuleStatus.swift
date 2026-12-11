/// Where one module is in its life: waiting to start, starting, started, failed, stopping or stopped.
public enum ModuleStatus: Sendable, Equatable {
    /// Not started yet.
    case waiting
    /// Starting now.
    case starting
    /// Started, in `duration`.
    case started(duration: Duration)
    /// Didn't start, or can't, because of `failure`.
    case failed(ModuleFailure)
    /// Stopping now.
    case stopping
    /// Stopped after it had started.
    case stopped

    /// Whether the module has started and not stopped.
    public var isStarted: Bool {
        if case .started = self { true } else { false }
    }
}

/// Why a module didn't start.
///
/// Two failures are equal when their module and reason are; the error a module threw is kept for the app to inspect,
/// but isn't compared.
public struct ModuleFailure: Sendable, Equatable, Identifiable {
    /// Why a module didn't start.
    public enum Reason: Sendable, Equatable {
        /// Its start threw ``ModuleFailure/error``.
        case threw
        /// Its start didn't end within its time limit, and was cancelled.
        case timedOut(after: Duration)
        /// A module it needs didn't start, so it wasn't started.
        case dependencyUnavailable(ModuleID)
        /// Its start ended without providing a capability it declared.
        case capabilityNotProvided(String)
        /// Its start was cancelled, as when the app stopped during start-up.
        case cancelled
    }

    /// The module that didn't start.
    public let module: ModuleID
    /// Why.
    public let reason: Reason
    /// The error its start threw, for ``Reason/threw``.
    public let error: (any Error)?

    /// Creates a failure.
    public init(module: ModuleID, reason: Reason, error: (any Error)? = nil) {
        self.module = module
        self.reason = reason
        self.error = error
    }

    /// The module that didn't start.
    public var id: ModuleID {
        module
    }

    /// Whether the module itself is fine, and only a module it needs didn't start.
    public var isDependencyFailure: Bool {
        if case .dependencyUnavailable = reason { true } else { false }
    }

    /// Whether two failures have the same module and reason.
    public static func == (lhs: ModuleFailure, rhs: ModuleFailure) -> Bool {
        lhs.module == rhs.module && lhs.reason == rhs.reason
    }
}
