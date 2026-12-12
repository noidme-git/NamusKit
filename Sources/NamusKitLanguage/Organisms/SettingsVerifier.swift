import Foundation
import NamusKitCore
import NamusKitIdentity
import NamusKitWire

/// Settings values from the app's settings endpoint that passed every check, ready to replace bundled defaults.
public struct VerifiedSettings: Hashable, Sendable {
    /// The accepted values, by setting key. A key not here keeps its bundled default.
    public let values: [Identifier: Value]
    /// How many keys of the payload were dropped: not declared, not remote, or out of their type or bounds.
    public let droppedCount: Int
    /// The payload's sequence number. Keep it, and pass it as `lastSequence` next time, so an older payload can't
    /// replace these values.
    public let sequence: Int
    /// When the values stop being valid; after it, the bundled defaults apply again until a newer payload arrives.
    public let expiry: Date
}

/// Checks a remote settings payload before any value in it is used.
///
/// The payload is the signed envelope `{"payload": "<canonical JSON>", "signature": "<base64url>"}`. `payload` is
/// the text of a canonical JSON object that binds the values to one app, one moment and one place in a sequence:
///
/// ```json
/// {"app":"shop","expires":"2026-12-12T00:00:00Z","sequence":42,"values":{"maximumQuantity":5}}
/// ```
///
/// `signature` is the Ed25519 signature of the payload's UTF-8 bytes by the private key whose public key the settings
/// file names in `remote.signedBy`. Signing the exact bytes, and requiring them to be canonical JSON, means there's
/// one way to read what was signed.
///
/// The payload as a whole is refused when it's too large, malformed, not canonical or badly signed; when it names
/// another app; when it has expired, or expires further off than ``Limits/remoteSettingsLifetime``; or when its
/// sequence is lower than the last one accepted, so a stored or replayed older payload can't roll a setting back.
///
/// Two things stay with the caller. `now` is the time expiry is checked against: pass the most trustworthy time the
/// app has. The lifetime only refuses a payload signed to stay valid too long; it doesn't stop a clock set back,
/// which makes an expired payload valid again for as long as the clock stays back. Only the sequence of the last
/// payload accepted stops that, and a replay at any time: it's the caller's to keep, where a wipe of the app's caches
/// doesn't reach it, and to pass every time, nil only before any payload was accepted. After a wipe that loses it,
/// any payload a clock calls unexpired is accepted again. Then every setting keeps its bundled default. Otherwise each
/// key is held alone: one that isn't declared, isn't marked `remote`, or whose value is outside its type, range,
/// choices or length is dropped and counted, and the rest are accepted. A setting is a value, never behaviour; the
/// validator has already made sure no remote value decides whether a person can reach a screen, a link or a
/// capability, or change state that could decide it later. A node a remote value reaches is gated unless every such
/// value in it, its fragment arguments included, is on a short allowlist of shapes that are never unavailable
/// (words read as they are, a limit read as it is, a bounded argument read as it is); and state a remote limit
/// bounds is followed as far as the value is carried.
///
/// ```swift
/// let verifier = SettingsVerifier(app: app, log: log)
/// let settings = try verifier.verify(response, at: .now, lastSequence: store.lastSettingsSequence)
/// store.lastSettingsSequence = settings.sequence
/// ```
public struct SettingsVerifier: Sendable {
    private let appID: Identifier
    private let settings: SettingsDefinition?
    private let reader: ContentReader
    private let limits: Limits
    private let log: Log

    /// A verifier for `app`'s settings, with the limits `app` was validated with, noting what it accepts and refuses
    /// under "language.settings": counts and reasons, never a value.
    public init(app: ValidatedApp, log: Log = .disabled) {
        appID = app.manifest.id
        settings = app.settings
        reader = app.contentReader
        limits = app.limits
        var log = log
        log.category = "language.settings"
        self.log = log
    }

    /// The values of `envelope` that may replace bundled defaults.
    ///
    /// - Parameters:
    ///   - envelope: The settings endpoint's response.
    ///   - now: The current time, which the payload's expiry is checked against.
    ///   - lastSequence: The sequence of the last payload accepted, the one guard against an older payload and a
    ///     clock set back; nil only when the app has never accepted one, as on its first load.
    /// - Throws: ``LanguageError/settingsRejected(_:)`` when the payload is refused as a whole.
    public func verify(
        _ envelope: Data,
        at now: Date,
        lastSequence: Int?
    ) throws(LanguageError) -> VerifiedSettings {
        do {
            let verified = try check(envelope, at: now, lastSequence: lastSequence)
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

    private func check(
        _ envelope: Data,
        at now: Date,
        lastSequence: Int?
    ) throws(LanguageError.SettingsRejection) -> VerifiedSettings {
        guard let settings, let remote = settings.remote, settings.values.values.contains(where: \.isRemote) else {
            throw .notDeclared
        }
        guard envelope.count <= limits.remoteSettingsBytes else { throw .tooLarge }
        let signed = try Self.signedBytes(of: envelope, verifiedBy: remote.signedBy)

        guard case .object(let payload)? = try? JSONValue(parsing: signed), payload.count == 4,
              case .string(let app)? = payload["app"],
              case .string(let expiresText)? = payload["expires"], let expiry = DateText.date(from: expiresText),
              case .number(let sequenceNumber)? = payload["sequence"], let sequence = Int(exactly: sequenceNumber),
              sequence >= 0,
              case .object(let object)? = payload["values"]
        else {
            throw .malformed
        }
        guard let canonical = try? CanonicalJSONEncoder().encode(JSONValue.object(payload)), canonical == signed else {
            throw .notCanonical
        }
        guard app == appID.rawValue else { throw .wrongApp }
        guard now < expiry else { throw .expired }
        guard expiry.timeIntervalSince(now) <= limits.remoteSettingsLifetime.seconds else { throw .expiresTooLate }
        if let lastSequence, sequence < lastSequence { throw .replayed }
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
        return VerifiedSettings(values: values, droppedCount: dropped, sequence: sequence, expiry: expiry)
    }

    /// The payload's bytes, once the envelope is strict JSON of exactly `payload` and `signature` and the signature
    /// verifies with `key`.
    private static func signedBytes(
        of envelope: Data,
        verifiedBy key: VerifyingKey
    ) throws(LanguageError.SettingsRejection) -> Data {
        guard case .object(let members)? = try? JSONValue(parsing: envelope), members.count == 2,
              case .string(let payloadText)? = members["payload"],
              case .string(let signatureText)? = members["signature"],
              let signature = try? Signature(base64URLEncoded: signatureText)
        else {
            throw .malformed
        }
        let signed = Data(payloadText.utf8)
        guard key.isValidSignature(signature, for: signed) else { throw .signatureInvalid }
        return signed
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
