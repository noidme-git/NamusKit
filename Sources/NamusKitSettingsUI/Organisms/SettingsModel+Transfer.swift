import Foundation
import NamusKitCore

extension SettingsModel {
    /// The settings that aren't private, with their current values, as JSON to keep as a backup or import on another
    /// device.
    ///
    /// Private settings are always left out, and so are links, actions and info, which hold no value. The JSON is a
    /// plain object of keys and values, sorted by key:
    /// `{"format":1,"values":{"appearance.theme":"dark","privacy.read-receipts":true}}`.
    public func exportValues() -> Data {
        let settings = registry.allSettings.filter(\.holdsValue)
        let exported = settings.filter { !$0.isPrivate }
        let export = SettingsExport(values: Dictionary(uniqueKeysWithValues: exported.compactMap { setting in
            values[setting.key].map { (setting.key, $0) }
        }))
        log.info("Exported \(exported.count) settings; left out \(settings.count - exported.count) private ones")
        return export.encoded()
    }

    /// Takes the values in an export made by ``exportValues()``, here or on another device, and saves them.
    ///
    /// Each value is checked against its setting as ``set(_:for:)`` checks it. A value that doesn't fit, or is for a
    /// key no section has, is left out and counted, and the rest are still taken; so is a value for a private setting,
    /// which no export of this kit carries. Each value taken is a change.
    ///
    /// - Returns: What the import changed and left out.
    /// - Throws: ``SettingsError/unreadableExport`` when the data isn't an export, and
    ///   ``SettingsError/unsupportedFormat`` when a newer version of the kit made it. Nothing changes then.
    @discardableResult
    public func importValues(from data: Data) throws(SettingsError) -> SettingsImportResult {
        let export: SettingsExport
        do {
            export = try SettingsExport(decoding: data)
        } catch {
            log.warning("Refused an import of \(data.count) bytes: \(error)")
            throw error
        }
        var result = SettingsImportResult()
        var changes: [SettingChange] = []
        for (rawKey, value) in export.values.sorted(by: { $0.key < $1.key }) {
            let key = SettingKey(rawKey)
            guard let setting = registry.setting(for: key), setting.holdsValue else {
                result.unknown += 1
                continue
            }
            guard !setting.isPrivate else {
                result.skippedPrivate += 1
                continue
            }
            guard let value, let checked = try? setting.validated(value) else {
                result.rejected.append(key)
                continue
            }
            guard values[key] != checked else {
                result.unchanged += 1
                continue
            }
            save(checked, for: key)
            changes.append(SettingChange(key: key, value: checked, cause: .import))
            result.changed.append(key)
        }
        log.info("""
            Imported \(export.values.count) values: \(result.changed.count) changed, \(result.unchanged) unchanged, \
            \(result.unknown) unknown
            """)
        if !result.rejected.isEmpty {
            log.warning("The import had \(result.rejected.count) values that don't fit their settings; kept those")
        }
        if result.skippedPrivate > 0 {
            log.warning("The import had \(result.skippedPrivate) values for private settings; left them out")
        }
        commit(changes)
        return result
    }
}
