import NamusKitCore

// The runtime's time limits beyond a run's: those no run reaches, noted as it's made, and the load time a tool's wait
// for a screen's data is held to.
extension AppRuntime {
    /// Returns once `session`'s sources have each first reported, or stopped, or once the load time, the limits'
    /// `loadTimeout`, has passed on the app's clock, whichever is first, and at once when the calling task is
    /// cancelled: for a tool that draws a screen once its data came, so a loader that never reports can't keep it
    /// waiting longer than the renderer waits for a load.
    package func settle(_ session: ScreenSession) async {
        let settling: @Sendable () async throws(Deadline.Ending) -> Void = { @MainActor in await session.settled() }
        _ = try? await Deadline.run(
            within: configuration.limits.loadTimeout,
            on: configuration.stopwatch,
            orThrow: { $0 },
            settling
        )
    }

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
