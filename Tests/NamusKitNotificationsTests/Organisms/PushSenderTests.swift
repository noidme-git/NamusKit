import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitTesting
import NamusKitWire
import Testing
@testable import NamusKitNotifications

/// Waking a device with a pass its owner gave, through a scripted push relay on a stub server: what the request
/// carries, what comes back, and the pushes a pass doesn't allow, which never leave the device.
@Suite("Push sender", .timeLimit(.minutes(1)))
struct PushSenderTests {
    static let calls = PushClasses(rawValue: 1 << 0)
    static let messages = PushClasses(rawValue: 1 << 4)
    static let ring = PushTemplate(name: "ring", classes: calls)
    static let message = PushTemplate(name: "message", classes: messages)

    /// A pass allowing `classes`, made by the device the sender wakes, whose relay gives `replies`.
    func pass(
        on fixture: PushPassBookFixture,
        classes: PushClasses = [calls, messages]
    ) async throws -> (PushPass, PassAudience) {
        await fixture.giveTokens()
        let audience = PassAudience()
        return (try await fixture.book.pass(for: audience, classes: classes), audience)
    }

    /// The pushes the relay received, in order.
    func pushes(_ fixture: PushPassBookFixture) -> [ScriptedPushRelay.Received] {
        fixture.relay.received.filter { $0.fields["op"] == .string("push") }
    }

    /// The `"result"` of an answer's JSON.
    func result(of outcome: PushRelayClient.Outcome) throws -> String? {
        guard case .answered(let json) = outcome, case .object(let answer) = try JSONValue(parsing: json),
              case .string(let result)? = answer["result"] else {
            return nil
        }
        return result
    }

    // MARK: The request

    @Test func aWakeSendsThePassTheTemplateAndTheHint() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("taken")])
        let (pass, audience) = try await pass(on: fixture)
        let hint = Data([0x01, 0x02, 0xFE, 0xFF])

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.ring, hint: hint)

        #expect(try result(of: outcome) == "taken")
        let push = try #require(pushes(fixture).only)
        guard case .object(let destination)? = push.fields["to"], case .string(let sent)? = destination["pass"] else {
            Issue.record("The push names no pass")
            return
        }
        #expect(destination.count == 1)
        #expect(try Base64URL.decode(sent) == pass.sealed)
        #expect(try fixture.relay.server.openPass(Base64URL.decode(sent)).audience == audience.bytes)
        #expect(push.fields["t"] == .string("ring"))
        #expect(push.fields["s"] == .string(Base64URL.encode(hint)))
        #expect(Set(push.fields.keys) == ["id", "ts", "op", "to", "t", "s"])
    }

    @Test func aWakeWithoutAHintOrACollapseIDSendsNeither() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("taken")])
        let (pass, _) = try await pass(on: fixture)

        _ = await PushSender(client: fixture.client).wake(pass, as: Self.message)

        let push = try #require(pushes(fixture).only)
        #expect(push.fields["t"] == .string("message"))
        #expect(Set(push.fields.keys) == ["id", "ts", "op", "to", "t"])
    }

    @Test func aCollapseIDGoesAsTheRelaysCollapseID() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("taken")])
        let (pass, _) = try await pass(on: fixture)

        _ = await PushSender(client: fixture.client).wake(pass, as: Self.message, collapseID: "transfer-7")

        #expect(try #require(pushes(fixture).only).fields["cid"] == .string("transfer-7"))
    }

    @Test func everyTryOfOnePushKeepsTheRequestIDItsCallerGives() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.networkConnectionLost)), .answer("taken")])
        let (pass, _) = try await pass(on: fixture)
        let sender = PushSender(client: fixture.client)
        let pushID = Data(0..<16)

        let first = await sender.wake(pass, as: Self.ring, hint: Data([1]), requestID: pushID)
        let second = await sender.wake(pass, as: Self.ring, hint: Data([1]), requestID: pushID)

        #expect(first == .noAnswer(mayHaveArrived: true))
        #expect(try result(of: second) == "taken")
        #expect(pushes(fixture).map(\.id) == [pushID, pushID])
    }

    // MARK: The proof a public pass needs

    /// The public pass of the device the sender wakes, bound to 32 bytes no one uses.
    func publicPass(on fixture: PushPassBookFixture) async throws -> PushPass {
        await fixture.giveTokens()
        let boundKey = Data(repeating: 0xC0, count: 32)
        return try await fixture.book.pass(for: .everyone, classes: Self.messages, boundTo: boundKey)
    }

    @Test func aWakeThroughThePublicPassCarriesTheProof() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("taken")])
        let pass = try await publicPass(on: fixture)
        let proof = Data((0..<32).map { UInt8($0) })

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.message, proof: proof)

        #expect(try result(of: outcome) == "taken")
        let push = try #require(pushes(fixture).only)
        #expect(push.fields["proof"] == .string(Base64URL.encode(proof)))
        #expect(push.fields["t"] == .string("message"))
        #expect(Set(push.fields.keys) == ["id", "ts", "op", "to", "t", "proof"])
    }

    @Test func aWakeThroughAPassForOnePersonGoesWithoutAProof() async throws {
        let fixture = PushPassBookFixture(replies: [.answer("taken")])
        let (pass, _) = try await pass(on: fixture)

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.ring)

        #expect(try result(of: outcome) == "taken")
        #expect(try #require(pushes(fixture).only).fields["proof"] == nil)
    }

    @Test(arguments: [0, 31, 33])
    func aProofThatIsntThe32BytesOfAnIDNeverLeavesTheDevice(byteCount: Int) async throws {
        let fixture = PushPassBookFixture()
        let pass = try await publicPass(on: fixture)

        let proof = Data(count: byteCount)

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.message, proof: proof)

        #expect(outcome == .notSent(reason: .invalidProof))
        #expect(pushes(fixture).isEmpty)
    }

    // MARK: What the pass allows

    @Test func aPushThePassDoesntAllowNeverLeavesTheDevice() async throws {
        let fixture = PushPassBookFixture()
        let (pass, _) = try await pass(on: fixture, classes: Self.messages)

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.ring, hint: Data([1]))

        #expect(outcome == .notSent(reason: .notAllowedByPass))
        #expect(pushes(fixture).isEmpty)
    }

    @Test func aTemplateNeedingClassesThePassOnlyPartlyAllowsIsRefused() async throws {
        let fixture = PushPassBookFixture()
        let (pass, _) = try await pass(on: fixture, classes: Self.calls)
        let both = PushTemplate(name: "ring.message", classes: [Self.calls, Self.messages])

        #expect(await PushSender(client: fixture.client).wake(pass, as: both) == .notSent(reason: .notAllowedByPass))
        #expect(pushes(fixture).isEmpty)
    }

    // MARK: What comes back

    @Test("The relay's answer comes back as it is", arguments: ["taken", "gone", "wait", "bad", "key", "unsent"])
    func theRelaysAnswerComesBack(result expected: String) async throws {
        let fixture = PushPassBookFixture(replies: [.answer(expected)])
        let (pass, _) = try await pass(on: fixture)

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.message)

        #expect(try result(of: outcome) == expected)
    }

    @Test func aRelayOutOfReachIsNoAnswerThatCantHaveArrived() async throws {
        let fixture = PushPassBookFixture(replies: [.response(.failure(.cannotConnectToHost))])
        let (pass, _) = try await pass(on: fixture)

        let outcome = await PushSender(client: fixture.client).wake(pass, as: Self.message)

        #expect(outcome == .noAnswer(mayHaveArrived: false))
    }
}

extension Collection {
    /// The one element, or nil when there are none or several.
    fileprivate var only: Element? {
        count == 1 ? first : nil
    }
}
