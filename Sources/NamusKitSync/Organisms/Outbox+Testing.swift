// What tests use to drive an outbox and look at its timer.
extension Outbox {
    /// Runs what's due now and waits for every send it starts, until nothing more is due: for tests that move a clock
    /// and then check what the outbox did. Never call it while a transport holds a send back.
    func settle() async {
        while true {
            step()
            guard await finishSends() else { return }
        }
    }

    /// Waits for the sends under way, and those they lead to, without running anything that's due: for tests that
    /// check the outbox's own timer starts what comes due. Never call it while a transport holds a send back.
    ///
    /// - Returns: Whether there were any sends to wait for.
    @discardableResult
    func finishSends() async -> Bool {
        var waited = false
        while !sendTasks.isEmpty {
            waited = true
            for task in Array(sendTasks.values) {
                await task.value
            }
        }
        return waited
    }

    /// When the outbox's timer next runs what's due, if it's set.
    var nextWake: Duration? {
        timerMark
    }
}
