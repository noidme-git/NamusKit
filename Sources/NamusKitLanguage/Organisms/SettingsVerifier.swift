import CryptoKit
import Foundation
import NamusKitCore
import NamusKitWire

/// Settings values from the app's settings endpoint that passed every check, ready to replace bundled defaults.
public struct VerifiedSettings: Hashable, Sendable {
    /// The accepted values, by setting key. A key not here keeps its bundled default.
    public let values: [Identifier: Value]
    /// How many keys of the payload were dropped: not declared, not remote, or out of their type or bounds.
    public let droppedCount: Int
}

/// Checks a remote settings payload before any value in it is used.
///
/// The payload is the signed envelope `{"values": "<canonical JSON>", "signature": "<base64url>"}`: `values` is the
/// text of a JSON object, and `signature` the Ed25519 signature of its UTF-8 bytes by the private key whose public key
/// the settings file names in `remote.signedBy`. Signing the exact bytes, and requiring them to be canonical JSON,
/// means there's one way to read what was signed.
///
/// The payload as a whole is refused when it's too large, malformed, not canonical or badly signed: every setting
/// keeps its bundled default. Then each key is held alone: one that isn't declared, isn't marked `remote`, or whose
/// value is outside its type, range, choices or length is dropped and counted, and the rest are accepted. A setting
/// is a value, never behaviour; the validator has already made sure no remote value decides whether a person can
/// reach a screen, a link or a capability.
///
/// ```swift
/// let verifier = SettingsVerifier(app: app, log: log)
/// let settings = try verifier.verify(payload)
/// ```
public struct SettingsVerifier: Sendable {
    private let settings: SettingsDefinition?
    private let key: Curve25519.Signing.PublicKey?
    private let reader: ContentReader
    private let limits: Limits
    private let log: Log

    /// A verifier for `app`'s settings, noting what it accepts and refuses under "language.settings": counts and
    /// reasons, never a value.
    public init(app: ValidatedApp, limits: Limits = .standard, log: Log = .disabled) {
        settings = app.settings
        key = app.settings?.remote.flatMap { Linker.verifyingKey($0.signedBy) }
        reader = app.contentReader(limits: limits)
        self.limits = limits
        var log = log
        log.category = "language.settings"
        self.log = log
    }

    /// The values of `payload` that may replace bundled defaults.
    ///
    /// - Throws: ``LanguageError/settingsRejected(_:)`` when the payload is refused as a whole.
    public func verify(_ payload: Data) throws(LanguageError) -> VerifiedSettings {
        do {
            let verified = try check(payload)
            if verified.droppedCount > 0 {
                log.warning("Dropped \(verified.droppedCount) remote setting(s) outside their declaration")
            }
            log.notice("Applied \(verified.values.count) remote setting(s)")
            return verified
        } catch {
            log.warning("Refused remote settings: \(public: error.rawValue)")
            throw .settingsRejected(error)
        }
    }

    private func check(_ payload: Data) throws(LanguageError.SettingsRejection) -> VerifiedSettings {
        guard let settings, let key, settings.values.values.contains(where: \.isRemote) else { throw .notDeclared }
        guard payload.count <= limits.remoteSettingsBytes else { throw .tooLarge }

        guard case .object(let envelope)? = try? JSONValue(parsing: payload), envelope.count == 2,
            case .string(let valuesText)? = envelope["values"],
            case .string(let signatureText)? = envelope["signature"],
            let signature = try? Base64URL.decode(signatureText), signature.count == 64
        else {
            throw .malformed
        }
        let signed = Data(valuesText.utf8)
        guard key.isValidSignature(signature, for: signed) else { throw .signatureInvalid }

        guard case .object(let object)? = try? JSONValue(parsing: signed) else { throw .malformed }
        guard let canonical = try? CanonicalJSONEncoder().encode(JSONValue.object(object)), canonical == signed else {
            throw .notCanonical
        }
        guard object.count <= limits.remoteSettingsKeys else { throw .tooLarge }

        var values: [Identifier: Value] = [:]
        var dropped = 0
        for (name, json) in object {
            guard let key = Identifier(rawValue: name), let setting = settings.values[key], setting.isRemote,
                  let value = accepted(json, for: setting) else {
                dropped += 1
                continue
            }
            values[key] = value
        }
        return VerifiedSettings(values: values, droppedCount: dropped)
    }

    /// The value `json` gives a setting, or nil when it's outside the setting's type or bounds.
    private func accepted(_ json: JSONValue, for setting: SettingsDefinition.Setting) -> Value? {
        var reader = reader
        guard let value = reader.read(json, as: setting.kind.valueType) else { return nil }
        if let range = setting.range {
            guard let number = Linker.number(of: value), range.contains(number) else { return nil }
        }
        if case .string(let text) = value {
            if !setting.choices.isEmpty, !setting.choices.contains(where: { $0.rawValue == text }) { return nil }
            if let maximum = setting.maximumLength, text.unicodeScalars.count > maximum { return nil }
        }
        return value
    }
}
