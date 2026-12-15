import NamusKitCore

// What the runtime notes of its limits as it's made.
extension AppRuntime {
    /// Notes at warning each time limit longer than a run's time, as ``RendererLimits`` lists them: a wait in a run
    /// ends by the time its run has left, so the run's end, not the limit, ends such a wait, as cancelled rather than
    /// failed, and the limit is never reached in a run.
    func noteTimeLimitsLongerThanARun() {
        let timePerRun = configuration.limits.timePerRun
        for (what, limit) in configuration.limits.timeLimitsLongerThanARun(in: app) {
            log.warning(
                """
                \(public: what), \(limit), is longer than timePerRun, \(timePerRun): a run's end cuts such a wait \
                first, as cancelled
                """
            )
        }
    }
}
