/// Where the app as a whole is in its life: before start-up, starting, running, stopping, stopped, or unable to start
/// because its modules or routes don't fit together.
public enum LifecyclePhase: Sendable, Equatable {
    /// Made, not started.
    case idle
    /// Starting its modules.
    case starting
    /// Start-up ended. Some modules may have failed: see ``AppModel/failures``. The app stays running while
    /// ``AppModel/start()`` tries them again.
    case running
    /// Stopping its modules.
    case stopping
    /// Every module that started has stopped.
    case stopped
    /// The modules or routes the app was given don't fit together, so nothing starts. A mistake in code.
    case misconfigured(AppError)
}

/// How far start-up has got: how many of the modules it set out to start have started, failed or been found
/// unavailable, and which one is starting now.
public struct StartupProgress: Sendable, Equatable {
    /// How many modules have started, failed or been found unavailable.
    public var settledCount: Int
    /// How many modules start-up set out to start.
    public var totalCount: Int
    /// The module starting now; nil between modules and outside start-up.
    public var currentModule: ModuleID?

    /// Creates a progress value.
    public init(settledCount: Int = 0, totalCount: Int = 0, currentModule: ModuleID? = nil) {
        self.settledCount = settledCount
        self.totalCount = totalCount
        self.currentModule = currentModule
    }

    /// The share settled, from 0 to 1; 1 when there was nothing to start.
    public var fractionCompleted: Double {
        totalCount == 0 ? 1 : Double(min(settledCount, totalCount)) / Double(totalCount)
    }
}
