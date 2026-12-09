import NamusKitCore

// MARK: Data wipe

extension CheckInTimer {
    /// Adds the timer's step to a data wipe: in the wipe's first phase, it stops the check-ins and forgets them, with
    /// their prompts, what's on its way and the missed check-in the escalation scheduler holds, without sending
    /// anything more. No all-clear goes: erasing an app's data doesn't mean the person is safe.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("safety.check-ins", phase: .stop) { [self] in
            try await forgetForWipe()
        })
    }

    func forgetForWipe() async throws {
        timer?.cancel()
        timer = nil
        plan = nil
        recipients = []
        lastCheckInDate = nil
        incident = nil
        phase = .idle
        reporter.discard()
        await removeEscalationForWipe()
        publishState()
        updatePrompts()
        await promptChange?.value
        do {
            try saved?.forget()
        } catch {
            log.error("Couldn't forget the kept check-ins for a data wipe: \(error)")
            throw error
        }
        log.info("Forgot the check-ins for a data wipe, without sending anything more")
    }
}
