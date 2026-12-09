import NamusKitCore

extension SettingsModel {
    /// Runs the action setting under `key`, and waits for it to finish.
    ///
    /// While it runs, its key is in ``runningActions``, and asking to run it again does nothing, so a second tap on a
    /// destructive action never runs it twice. A screen asks the person first before running a destructive one.
    ///
    /// - Throws: ``SettingsError/unknownKey(_:)`` when no section has a setting under `key`,
    ///   ``SettingsError/holdsNoValue(_:)`` when it isn't an action, and whatever the action throws.
    public func perform(_ key: SettingKey) async throws {
        guard let setting = registry.setting(for: key) else {
            log.warning("Refused to run \(public: key): no section has it")
            throw SettingsError.unknownKey(key)
        }
        guard case .action(_, let action) = setting.kind else {
            log.warning("Refused to run \(public: key): it isn't an action")
            throw SettingsError.holdsNoValue(key)
        }
        guard runningActions.insert(key).inserted else {
            log.debug("\(public: key) is running already; not started again")
            return
        }
        defer { runningActions.remove(key) }
        log.info("Running \(public: key)")
        do {
            try await action()
        } catch {
            log.error("\(public: key) failed: \(error)")
            throw error
        }
        log.info("Finished \(public: key)")
    }
}
