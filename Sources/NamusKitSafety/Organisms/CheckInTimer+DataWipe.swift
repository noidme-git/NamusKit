import NamusKitCore

// MARK: Data wipe

extension CheckInTimer {
    /// Adds the timer's step to a data wipe: in the wipe's first phase, it stops the check-ins and forgets them, with
    /// their prompts and what's on its way, without sending anything more. No all-clear goes: erasing an app's data
    /// doesn't mean the person is safe.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("safety.check-ins", phase: .stop) { [self] in
            await forgetForWipe()
        })
    }

    func forgetForWipe() async {
        timer?.cancel()
        timer = nil
        reporter.discard()
        plan = nil
        recipients = []
        lastCheckInDate = nil
        incident = nil
        phase = .idle
        saved?.remove()
        isSaved = false
        publishState()
        updatePrompts()
        await promptChange?.value
        log.info("Forgot the check-ins for a data wipe, without sending anything more")
    }
}
