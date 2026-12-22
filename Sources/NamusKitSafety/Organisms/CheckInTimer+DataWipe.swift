import NamusKitCore

// MARK: Data wipe

extension CheckInTimer {
    /// Adds the timer's step to a data wipe: in the wipe's first phase, it stops the check-ins and forgets them, with
    /// their prompts and what's on its way, without sending anything more. No all-clear goes: erasing an app's data
    /// doesn't mean the person is safe.
    ///
    /// What the escalation scheduler may hold is removed as well. The step waits up to 10 seconds for the first try,
    /// so the removal goes before the wipe's later phases erase what the scheduler may need, such as the app's
    /// credentials, but it doesn't hold the wipe up for a scheduler that can't be reached: until the scheduler confirms
    /// each removal, the timer keeps trying while the app runs, and keeps only the incidents' identifiers, so the next
    /// launch goes on trying.
    ///
    /// The step fails with ``SafetyError/storeUnavailable`` while what the timer kept can't be read yet, before the
    /// device's first unlock, so that ``DataWipe/resume()`` runs it again once it can. What a newer version of the kit
    /// kept, this one never reads. With an escalation scheduler, the step fails with
    /// ``SafetyError/storeFromNewerVersion`` until a version that reads it runs, as it may name a missed check-in the
    /// scheduler holds, which only that version can remove. Without one, nothing it names is held anywhere else, and
    /// the prompts have identifiers of their own, so the step forgets it unread and the wipe goes on.
    public nonisolated func register(into registry: inout Registry) {
        registry.add(DataWipe.Step("safety.check-ins", phase: .stop) { [self] in
            try await forgetForWipe()
        })
    }

    func forgetForWipe() async throws {
        reload()
        if let unreadableStore, unreadableStore == .storeUnavailable || escalations != nil {
            log.error("Couldn't forget the check-ins for a data wipe: what they kept can't be read yet")
            throw unreadableStore
        }
        if isWaitingForStore {
            log.notice("Forgetting the check-ins a newer version kept without reading them: no scheduler holds them")
            // Unread, they were never taken up, so the prompts a run before scheduled aren't counted yet.
            scheduledPrompts = promptsARunBeforeMayHaveLeft
        }
        timer?.cancel()
        timer = nil
        plan = nil
        recipients = []
        lastCheckInDate = nil
        incident = nil
        phase = .idle
        // Nothing after the wipe shares an identifier with what's from before it, a removal still on its way included.
        nextMissedCheckIn = MissedCheckInIDs()
        reporter.discard()
        publishState()
        updatePrompts()
        await promptChange?.value
        do {
            try saved?.forget()
        } catch {
            log.error("Couldn't forget the kept check-ins for a data wipe: \(error)")
            throw error
        }
        unreadableStore = nil
        removeEscalationsForWipe()
        save()
        log.info("Forgot the check-ins for a data wipe, without sending anything more")
        await waitForHandOff(timeLimit: Self.wipeHandOffTimeLimit)
    }

    /// The longest a data wipe waits for the escalation scheduler's first try.
    static let wipeHandOffTimeLimit = Duration.seconds(10)
}
