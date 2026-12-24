import Foundation
import NamusKitCore
import NamusKitWire

/// Wakes another person's device through the app's push relay, with the pass that device gave this one.
///
/// The pass is sealed to the relay, so the sender never learns the device's tokens: it hands the pass back with the
/// template the push is made from, and the relay sends it. A push the pass doesn't allow never leaves this device:
///
/// ```swift
/// let sender = PushSender(client: relay, log: log)
///
/// switch await sender.wake(pass, as: .ring, hint: sealedCall, requestID: callID) {
/// case .answered(let json):
///     handle(json)                     // the relay's answer, such as "taken", or "gone" for a pass that lapsed
/// case .notSent:
///     break                            // nothing left the device, as for a push the pass doesn't allow
/// case .noAnswer(let mayHaveArrived):
///     retryLater(sameID: mayHaveArrived)
/// }
/// ```
///
/// A push through a device's public pass, the one it publishes for people it doesn't know, proves a write to the key
/// the pass is bound to: give the 32-byte ID of what was written, such as a message sealed to its owner, as `proof`.
///
/// The relay answers a push that a block or a mute drops as it answers one it sends, so the answer never tells the
/// sender it's blocked.
///
/// A push is the operation `"push"`, whose fields, beside the `"id"`, `"ts"` and `"op"` the client adds, are `"to"`,
/// an object whose `"pass"` is the pass; `"t"`, the template's name; and, when given, `"s"`, the hint, `"cid"`, the
/// collapse ID, and `"proof"`, the proof. Bytes are in unpadded base64url.
public struct PushSender: Sendable {
    /// The relay's operation that sends a push.
    static let operation = "push"
    /// The size of a proof: the ID of a write to the key a public pass is bound to.
    static let proofByteCount = 32

    private let client: PushRelayClient
    private let log: Log

    /// Creates a sender.
    ///
    /// - Parameters:
    ///   - client: The app's push relay client, which the pushes are sent with.
    ///   - log: Where the sender notes what came of each push, under the "notifications.push-sender" category: the
    ///     relay's result and the template's classes, never a pass, a hint, a template's name or a collapse ID.
    public init(client: PushRelayClient, log: Log = .disabled) {
        var log = log
        log.category = "notifications.push-sender"
        self.client = client
        self.log = log
    }

    /// Asks the relay to wake the device that made `pass`, with a push made from `template`.
    ///
    /// - Parameters:
    ///   - pass: The pass the device gave this one.
    ///   - template: The template the relay makes the push from. The pass must allow every class it names.
    ///   - hint: Bytes the push carries to the device, for a template that takes them, such as a call's details
    ///     sealed to the person called; nil for none.
    ///   - collapseID: The ID under which a later push replaces this one on the device, for a template that takes one;
    ///     nil for none.
    ///   - requestID: The 16-byte ID of the push, the same for every try of it, so the relay sends it once; nil for a
    ///     fresh one.
    ///   - proof: For a public pass, the 32-byte ID of the write to the key it's bound to that the push proves, which
    ///     the relay saw lately and takes for one push; nil for a pass made for one person, which needs none.
    /// - Returns: What came of it: ``PushRelayClient/NotSentReason/notAllowedByPass`` when the pass doesn't allow the
    ///   template's classes, and ``PushRelayClient/NotSentReason/invalidProof`` when a proof isn't 32 bytes, as
    ///   nothing is sent then.
    public func wake(
        _ pass: PushPass,
        as template: PushTemplate,
        hint: Data? = nil,
        collapseID: String? = nil,
        requestID: Data? = nil,
        proof: Data? = nil
    ) async -> PushRelayClient.Outcome {
        guard pass.classes.isSuperset(of: template.classes) else {
            log.warning("Sent no push of classes \(template.classes.rawValue): the pass doesn't allow them")
            return .notSent(reason: .notAllowedByPass)
        }
        guard proof.map({ $0.count == Self.proofByteCount }) ?? true else {
            log.warning("Sent no push of classes \(template.classes.rawValue): its proof isn't 32 bytes")
            return .notSent(reason: .invalidProof)
        }
        let fields = Self.fields(of: pass, as: template, hint: hint, collapseID: collapseID, proof: proof)
        let outcome = await client.send(fields, operation: Self.operation, requestID: requestID)
        note(outcome, of: template)
        return outcome
    }

    /// The fields of a push of `pass` made from `template`, as the relay reads them: the pass, the template's name,
    /// and the hint, the collapse ID and the proof, each when given.
    static func fields(
        of pass: PushPass,
        as template: PushTemplate,
        hint: Data?,
        collapseID: String?,
        proof: Data?
    ) -> [String: JSONValue] {
        var fields: [String: JSONValue] = [
            "to": ["pass": .string(Base64URL.encode(pass.sealed))],
            "t": .string(template.name)
        ]
        if let hint {
            fields["s"] = .string(Base64URL.encode(hint))
        }
        if let collapseID {
            fields["cid"] = .string(collapseID)
        }
        if let proof {
            fields["proof"] = .string(Base64URL.encode(proof))
        }
        return fields
    }

    /// Logs what came of a push: the relay's result when it's one of its own words, never anything else it said.
    private func note(_ outcome: PushRelayClient.Outcome, of template: PushTemplate) {
        let classes = template.classes.rawValue
        switch outcome {
        case .answered(let json):
            guard case .object(let answer)? = try? JSONValue(parsing: json),
                  case .string(let result)? = answer["result"], Self.results.contains(result) else {
                log.warning("The push relay gave an answer of its own to a push of classes \(classes)")
                return
            }
            if result == "taken" {
                log.info("The push relay took a push of classes \(classes)")
            } else {
                log.warning("The push relay answered a push of classes \(classes): \(public: result)")
            }
        case .notSent:
            log.warning("Sent no push of classes \(classes)")
        case .noAnswer(let mayHaveArrived):
            log.warning("No answer to a push of classes \(classes); it may have arrived: \(mayHaveArrived)")
        }
    }

    /// The results a push relay answers a push with, which the log may write as they are.
    private static let results: Set<String> = ["taken", "gone", "wait", "key", "bad", "unsent", "unknown"]
}
