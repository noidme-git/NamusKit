import CryptoKit
import Foundation
import NamusKitWire

extension Linker {
    // MARK: Settings

    mutating func checkSettings() {
        guard let located = project.settings else { return }
        let settings = located.value
        let file = located.path
        for key in settings.values.keys.sorted() {
            guard let setting = settings.values[key] else { continue }
            let pointer = JSONPointer.root.appending("values").appending(key.rawValue)
            let value = checkLiteral(
                setting.defaultValue,
                fits: setting.kind.valueType,
                file: file,
                at: pointer.appending("default")
            )
            if let range = setting.range {
                if setting.kind == .integer || setting.kind == .number {
                    if let number = value.flatMap(Self.number(of:)), !range.contains(number) {
                        report(
                            .valueOutOfRange,
                            file: file,
                            at: pointer.appending("default"),
                            "The default is outside the setting's range."
                        )
                    }
                } else {
                    report(
                        .invalidFormat,
                        file: file,
                        at: pointer.appending("range"),
                        "Only a number setting has a range."
                    )
                }
            }
            if !setting.choices.isEmpty || setting.maximumLength != nil {
                if setting.kind == .string, case .string(let text)? = value {
                    if !setting.choices.isEmpty, !setting.choices.contains(where: { $0.rawValue == text }) {
                        report(
                            .valueOutOfRange,
                            file: file,
                            at: pointer.appending("default"),
                            "The default is one of the setting's choices."
                        )
                    }
                    if let maximum = setting.maximumLength, text.unicodeScalars.count > maximum {
                        report(
                            .valueOutOfRange,
                            file: file,
                            at: pointer.appending("default"),
                            "The default is longer than the setting's maxLength."
                        )
                    }
                } else if setting.kind != .string {
                    report(.invalidFormat, file: file, at: pointer, "Only a string setting has choices or a maxLength.")
                }
            }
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
        guard let remote = settings.remote else {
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
        let pointer = JSONPointer.root.appending("remote")
        if let endpoint = endpoint(named: remote.endpoint) {
            if endpoint.method != .get {
                report(
                    .invalidSettingsEndpoint,
                    file: file,
                    at: pointer.appending("endpoint"),
                    "Remote settings are read with GET."
                )
            }
        } else {
            report(
                .unknownEndpoint,
                file: file,
                at: pointer.appending("endpoint"),
                "No data file has the endpoint \(remote.endpoint)."
            )
        }
        if Self.verifyingKey(remote.signedBy) == nil {
            report(
                .invalidFormat,
                file: file,
                at: pointer.appending("signedBy"),
                "The key isn't an Ed25519 public key: 32 bytes in 43 characters of base64url."
            )
        }
    }

    /// The Ed25519 public key a settings file names, or nil when the text isn't one.
    static func verifyingKey(_ text: String) -> Curve25519.Signing.PublicKey? {
        guard let bytes = try? Base64URL.decode(text), bytes.count == 32 else { return nil }
        return try? Curve25519.Signing.PublicKey(rawRepresentation: bytes)
    }
}
