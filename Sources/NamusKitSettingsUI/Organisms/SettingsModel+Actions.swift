import NamusKitCore

extension SettingsModel {
    /// Runs the action setting under `key`, and waits for it to finish.
    ///
    /// While it runs, its key is in ``runningActions``. Asking to run it again then starts no second run, so a second
    /// tap on a destructive action never runs it twice: the second call waits for the run under way, and returns or
    /// throws when it does. Cancelling the call that started the run cancels the action. A screen asks the person
    /// first before running a destructive one.
    ///
    /// - Throws: ``SettingsError/unknownKey(_:)`` when no section has a setting under `key`,
    ///   ``SettingsError/notAnAction(_:)`` when it isn't an action, and whatever the action throws.
    public func perform(_ key: SettingKey) async throws {
        guard let setting = registry.setting(for: key) else {
            log.warning("Refused to run \(public: key): no section has it")
            throw SettingsError.unknownKey(key)
        }
        guard case .action(_, let action) = setting.kind else {
            log.warning("Refused to run \(public: key): it isn't an action")
            throw SettingsError.notAnAction(key)
        }
        if let run = actionRuns[key] {
            log.debug("\(public: key) is running already; waiting for that run")
            try await run.value
            return
        }
        let run = Task { try await self.run(action, under: key) }
        actionRuns[key] = run
        runningActions.insert(key)
        try await withTaskCancellationHandler {
            try await run.value
        } onCancel: {
            run.cancel()
        }
    }

    /// Runs `action`, logs how it ended, and marks it as no longer running.
    private func run(_ action: @Sendable () async throws -> Void, under key: SettingKey) async throws {
        defer {
            actionRuns[key] = nil
            runningActions.remove(key)
        }
        log.info("Running \(public: key)")
        do {
            try await action()
        } catch let error as CancellationError {
            log.notice("\(public: key) stopped: it was cancelled")
            throw error
        } catch {
            log.error("\(public: key) failed: \(error)")
            throw error
        }
        log.info("Finished \(public: key)")
    }
}
