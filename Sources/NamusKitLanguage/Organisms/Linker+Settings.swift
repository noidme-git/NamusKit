import Foundation
import NamusKitWire

extension Linker {
    // MARK: Settings

    /// Checks the settings file: each setting's default against its type, range, choices and length, at most the
    /// limit of remote settings, and the signed endpoint they come from.
    mutating func checkSettings() {
        guard let located = project.settings else { return }
        let settings = located.value
        let file = located.path
        for key in settings.values.keys.sorted() {
            guard let setting = settings.values[key] else { continue }
            checkSetting(setting, file: file, at: JSONPointer.root.appending("values").appending(key.rawValue))
            if setting.isRemote { remoteSettings.insert(key) }
        }
        if remoteSettings.count > limits.remoteSettingsKeys {
            report(
                .outOfRange,
                file: file,
                at: JSONPointer.root.appending("values"),
                "At most \(limits.remoteSettingsKeys) settings may be changed remotely."
            )
        }
        checkRemoteSource(settings.remote, file: file)
    }

    /// A setting's default: of its type, inside its range when it's a number, and one of its choices and within its
    /// length when it's a string.
    private mutating func checkSetting(_ setting: SettingsDefinition.Setting, file: String, at pointer: JSONPointer) {
        let value = checkLiteral(
            setting.defaultValue,
            fits: setting.kind.valueType,
            file: file,
            at: pointer.appending("default")
        )
        let defaultPointer = pointer.appending("default")
        if let range = setting.range {
            if setting.kind != .integer && setting.kind != .number {
                report(.invalidFormat, file: file, at: pointer.appending("range"), "Only a number setting has a range.")
            } else if let number = value.flatMap(Self.number(of:)), !range.contains(number) {
                report(.valueOutOfRange, file: file, at: defaultPointer, "The default is outside the setting's range.")
            }
        }
        guard !setting.choices.isEmpty || setting.maximumLength != nil else { return }
        guard setting.kind == .string else {
            return report(.invalidFormat, file: file, at: pointer, "Only a string setting has choices or a maxLength.")
        }
        guard case .string(let text)? = value else { return }
        if !setting.choices.isEmpty, !setting.choices.contains(where: { $0.rawValue == text }) {
            report(.valueOutOfRange, file: file, at: defaultPointer, "The default is one of the setting's choices.")
        }
        if let maximum = setting.maximumLength, text.unicodeScalars.count > maximum {
            let message = "The default is longer than the setting's maxLength."
            report(.valueOutOfRange, file: file, at: defaultPointer, message)
        }
    }

    /// Where remote settings come from: present when a setting is remote, a declared endpoint read with GET, and
    /// fetched again after a time longer than none, so no device asks the backend again without pause.
    private mutating func checkRemoteSource(_ remote: SettingsDefinition.Remote?, file: String) {
        guard let remote else {
            if !remoteSettings.isEmpty {
                report(
                    .missingKey,
                    file: file,
                    at: .root,
                    "A setting marked remote needs the file's remote: the endpoint and the key that signs its values."
                )
            }
            return
        }
        if remote.refresh <= .zero {
            report(
                .outOfRange,
                file: file,
                at: JSONPointer.root.appending("remote").appending("refresh"),
                "Remote settings are fetched again after a time longer than none, such as PT6H."
            )
        }
        let pointer = JSONPointer.root.appending("remote").appending("endpoint")
        guard let endpoint = endpoint(named: remote.endpoint) else {
            let message = "No data file has the endpoint \(remote.endpoint)."
            return report(
                .unknownEndpoint, file: file, at: pointer, message,
                naming: remote.endpoint.rawValue, among: endpointNames
            )
        }
        if endpoint.method != .get {
            report(.invalidSettingsEndpoint, file: file, at: pointer, "Remote settings are read with GET.")
        }
    }
}
