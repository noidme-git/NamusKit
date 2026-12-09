import NamusKitCore

// MARK: Data wipe

extension Notifier {
    /// Adds the notifier's two steps to a data wipe.
    ///
    /// The first runs before anything is erased, so nothing personal stays on the lock screen while the rest of the
    /// wipe runs: it cancels every scheduled notification, takes every delivered one down, including those still on
    /// their way, removes the badge, and holds back whatever is scheduled until the last step. The last runs once
    /// everything else is erased: it takes down anything that arrived meanwhile, and lets scheduling work again.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("notifications", phase: .stop) { [self] in
            await clearForWipe(isFinished: false)
        })
        registry.add(DataWipe.Step("notifications.final", phase: .finish) { [self] in
            await clearForWipe(isFinished: true)
        })
    }

    private func clearForWipe(isFinished: Bool) async {
        isWiping = !isFinished
        removeAll()
        // A badge holds no more than a number: a refusal, such as when badges aren't allowed, mustn't keep the wipe
        // pending.
        try? await setBadgeCount(0)
        if isFinished {
            log.info("Showing new notifications again: the data wipe finished")
        } else {
            log.info("Holding back new notifications until the data wipe finishes")
        }
    }
}
