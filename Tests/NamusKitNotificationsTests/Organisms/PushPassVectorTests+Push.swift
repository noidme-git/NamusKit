import Foundation
import NamusKitWire
import Testing
@testable import NamusKitNotifications

// The push-passes area's push case: a wake through the public pass, with the proof it needs, as the relay gets it.

extension PushPassVectorTests {
    /// The push case: a wake through the "public-pass" case's pass, made from a template named "message", with the
    /// proof a public pass needs.
    struct PushSample: Sendable {
        let name = "push-public-pass"
        let template = PushTemplate(name: "message", classes: PushClasses(rawValue: 0b0001_0000))

        /// The pass the push goes through: the "public-pass" case's.
        func pass() throws -> PushPass {
            let sample = try #require(PushPassVectorTests.passSamples.first { $0.name == "public-pass" })
            return PushPass(
                sealed: try PushPassVectorTests.sealed(sample),
                classes: sample.classes,
                softEndDate: Date(timeIntervalSince1970: TimeInterval(sample.softEnd))
            )
        }

        /// The ID of the write to the pass's bound key that the push proves.
        var proof: Data {
            PushPassVectorTests.bytes(name, "proof", count: 32)
        }

        /// The push's request ID.
        var requestID: Data {
            PushPassVectorTests.bytes(name, "request-id", count: 16)
        }

        /// The request as the relay gets it: made with the kit's own code, with the `"id"`, `"ts"` and `"op"` a push
        /// relay client adds.
        func request() throws -> [String: JSONValue] {
            var request = PushSender.fields(of: try pass(), as: template, hint: nil, collapseID: nil, proof: proof)
            request["id"] = .string(Base64URL.encode(requestID))
            request["ts"] = .number(Double(PushPassVectorTests.time))
            request["op"] = .string(PushSender.operation)
            return request
        }
    }

    @Test func thePushCarriesThePublicPassAndItsProofAsTheFormatSays() throws {
        let sample = PushSample()
        let pass = try sample.pass()
        let request = try sample.request()

        #expect(Set(request.keys) == ["id", "ts", "op", "to", "t", "proof"])
        #expect(request["op"] == .string("push"))
        #expect(request["to"] == ["pass": .string(Base64URL.encode(pass.sealed))])
        #expect(request["t"] == .string("message"))
        #expect(request["proof"] == .string(Base64URL.encode(sample.proof)))
        #expect(pass.classes.isSuperset(of: sample.template.classes))
    }
}
