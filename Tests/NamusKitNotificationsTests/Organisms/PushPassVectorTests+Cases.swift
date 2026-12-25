import Foundation
import NamusKitWire
@testable import NamusKitNotifications

// The cases of the push-passes area as its file writes them: what each case starts from and what the kit makes of it.

extension PushPassVectorTests {
    /// What a pass case starts from: the relay's key and label, the pinned ephemeral key, and what the pass carries:
    /// the VoIP token for one person, or the bound key and the app's ID, as text, for everyone.
    struct PassInput: Encodable, Sendable {
        let alertToken: String
        let appID: String?
        let audience: String
        let boundKey: String?
        let classes: UInt8
        let ephemeralPrivateKey: String
        let installKey: String
        let kind: String
        let madeAt: Int64
        let passLabel: String
        let serverKeyID: UInt8
        let serverPrivateKey: String
        let softEnd: Int64
        let voipToken: String?

        init(sample: PassSample) throws {
            let contents = try sample.contents()
            let isPublic = sample.appID != nil
            alertToken = Hex.encode(contents.alertToken)
            appID = sample.appID
            audience = Hex.encode(contents.audience.bytes)
            boundKey = isPublic ? Hex.encode(sample.boundKey) : nil
            classes = contents.classes.rawValue
            ephemeralPrivateKey = Hex.encode(PinnedEphemeralKey.rawRepresentation)
            installKey = Hex.encode(contents.installKey.rawRepresentation)
            kind = isPublic ? "public-pass" : "pass"
            madeAt = contents.madeAt
            passLabel = Hex.encode(sample.label)
            serverKeyID = sample.keyID
            serverPrivateKey = Hex.encode(try sample.serverKey().rawRepresentation)
            softEnd = contents.softEnd
            voipToken = isPublic ? nil : Hex.encode(sample.voipToken)
        }
    }

    /// What the format makes of a pass case: the bytes inside, the sealed pass, and its audience's entry key.
    struct PassExpect: Encodable, Sendable {
        let entryKey: String
        let plaintext: String
        let sealed: String

        init(sample: PassSample, sealed: Data) throws {
            let contents = try sample.contents()
            let key = PushLineRequest.entryKey(installKey: contents.installKey, audience: contents.audience)
            entryKey = Hex.encode(key)
            plaintext = Hex.encode(try PushPassLayout.plaintext(of: contents))
            self.sealed = Hex.encode(sealed)
        }
    }

    /// What a set case starts from: the install key, the label, the request's ID and time, how long a line that
    /// denies lasts, the not-before time if any, and each line's audience and whether it denies.
    struct SetInput: Encodable, Sendable {
        let entries: [SetEntryInput]
        let installKey: String
        let installPrivateKey: String
        let kind = "set"
        let lineLife: Int64
        let linesLabel: String
        let notBefore: Int64?
        let requestID: String
        let time: Int64

        init(sample: SetSample) throws {
            let key = try sample.installKey()
            entries = sample.entries.map { SetEntryInput(audience: Hex.encode($0.audience.bytes), deny: $0.denies) }
            installKey = Hex.encode(key.verifyingKey.rawRepresentation)
            installPrivateKey = Hex.encode(key.rawRepresentation)
            lineLife = PushPassVectorTests.lineLife
            linesLabel = Hex.encode(sample.label)
            notBefore = sample.notBefore
            requestID = Hex.encode(sample.requestID)
            time = PushPassVectorTests.time
        }
    }

    /// One line of a set case: its audience, and whether it denies or is taken away.
    struct SetEntryInput: Encodable, Sendable {
        let audience: String
        let deny: Bool
    }

    /// What the format makes of a set case: what the signature covers, and the request without its signature.
    struct SetExpect: Encodable, Sendable {
        let message: String
        let request: [String: JSONValue]
    }

    /// What the push case starts from: the pass, the template's name, the proof, and the request's ID and time.
    struct PushInput: Encodable, Sendable {
        let kind = "push"
        let pass: String
        let proof: String
        let requestID: String
        let template: String
        let time: Int64

        init(sample: PushSample) throws {
            pass = Hex.encode(try sample.pass().sealed)
            proof = Hex.encode(sample.proof)
            requestID = Hex.encode(sample.requestID)
            template = sample.template.name
            time = PushPassVectorTests.time
        }
    }

    /// What the kit makes of the push case: the request as the relay gets it.
    struct PushExpect: Encodable, Sendable {
        let request: [String: JSONValue]
    }
}
