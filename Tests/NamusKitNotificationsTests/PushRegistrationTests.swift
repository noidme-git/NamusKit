import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

@Suite("Push registration")
struct PushRegistrationTests {
    let store = InMemoryKeyValueStore()
    let server = TokenServer()

    func makeRegistration(log: Log? = nil) -> PushRegistration {
        PushRegistration(store: store, log: log) { [server] token in
            try await server.upload(token)
        }
    }

    let token = Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFF])
    let tokenHex = "0001abcdef7f80ff"
    let newToken = Data(repeating: 0x42, count: 32)
    let newTokenHex = String(repeating: "42", count: 32)

    @Test func theFirstTokenIsUploadedAsLowercaseHex() async throws {
        let registration = makeRegistration()

        try await registration.update(deviceToken: token)

        #expect(server.received == [tokenHex])
        #expect(await registration.deviceToken == tokenHex)
    }

    @Test func theSameTokenIsntUploadedAgainEvenAfterARelaunch() async throws {
        try await makeRegistration().update(deviceToken: token)

        let relaunched = makeRegistration()
        try await relaunched.update(deviceToken: token)
        try await relaunched.update(deviceToken: token)

        #expect(server.attempts == [tokenHex])
    }

    @Test func aChangedTokenIsUploaded() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)

        try await registration.update(deviceToken: newToken)

        #expect(server.received == [tokenHex, newTokenHex])
        #expect(await registration.deviceToken == newTokenHex)
    }

    @Test func aFailedUploadIsTriedAgainNextTime() async throws {
        let registration = makeRegistration()
        server.failNext()

        await #expect(throws: TestFailure.self) {
            try await registration.update(deviceToken: token)
        }
        try await registration.update(deviceToken: token)

        #expect(server.attempts == [tokenHex, tokenHex])
        #expect(server.received == [tokenHex])
    }

    @Test func uploadingIfNeededRetriesAFailureAndOtherwiseDoesNothing() async throws {
        let registration = makeRegistration()
        try await registration.uploadIfNeeded()
        #expect(server.attempts.isEmpty)
        server.failNext()
        try? await registration.update(deviceToken: token)

        try await registration.uploadIfNeeded()
        try await registration.uploadIfNeeded()

        #expect(server.attempts == [tokenHex, tokenHex])
    }

    @Test func callsForTheSameTokenShareOneUpload() async throws {
        let registration = makeRegistration()
        server.holdUploads()
        let first = Task { try await registration.update(deviceToken: token) }
        await server.waitForHeldUploads(1)
        let second = Task { try await registration.update(deviceToken: token) }
        let third = Task { try await registration.uploadIfNeeded() }

        server.letUploadsThrough()
        try await first.value
        try await second.value
        try await third.value

        #expect(server.attempts == [tokenHex])
    }

    @Test func aTokenThatChangesDuringAnUploadIsUploadedAfterIt() async throws {
        let registration = makeRegistration()
        server.holdUploads()
        let first = Task { try await registration.update(deviceToken: token) }
        await server.waitForHeldUploads(1)
        let second = Task { try await registration.update(deviceToken: newToken) }

        server.letUploadsThrough()
        try await first.value
        try await second.value

        #expect(server.received == [tokenHex, newTokenHex])
        let relaunched = makeRegistration()
        try await relaunched.update(deviceToken: newToken)
        #expect(server.attempts == [tokenHex, newTokenHex])
    }

    @Test func forgettingTheUploadedTokenUploadsItAgain() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)

        await registration.forgetUploadedToken()
        try await registration.uploadIfNeeded()

        #expect(server.received == [tokenHex, tokenHex])
    }

    @Test func forgettingDuringAnUploadUploadsAgainAfterIt() async throws {
        let registration = makeRegistration()
        server.holdUploads()
        let uploading = Task { try await registration.update(deviceToken: token) }
        await server.waitForHeldUploads(1)

        await registration.forgetUploadedToken()
        server.letUploadsThrough()
        try await uploading.value

        #expect(server.received == [tokenHex, tokenHex])
    }

    @Test func anEmptyTokenIsIgnored() async throws {
        let registration = makeRegistration()

        try await registration.update(deviceToken: Data())

        #expect(server.attempts.isEmpty)
        #expect(await registration.deviceToken == nil)
    }

    @Test func theStoreHoldsAHashNeverTheToken() async throws {
        let registration = makeRegistration()

        try await registration.update(deviceToken: token)

        let saved = try #require(store.load("notifications.device-token"))
        #expect(saved == PushRegistration.digest(of: tokenHex))
        #expect(saved.range(of: token) == nil)
        #expect(saved.range(of: Data(tokenHex.utf8)) == nil)
    }

    @Test func logsNeverCarryTheToken() async throws {
        let sink = InMemoryLogSink()
        let registration = makeRegistration(
            log: Log(category: "push", sink: sink, minimumLevel: .debug, redactor: Redactor())
        )
        server.failNext()

        try? await registration.update(deviceToken: token)
        try await registration.update(deviceToken: token)

        #expect(sink.entries.count >= 3)
        #expect(sink.entries.allSatisfy { !$0.message.contains(tokenHex) })
    }

    @Test func theWipeStepForgetsTheTokenUntilTheSystemHandsItInAgain() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        var registry = Registry()
        registration.register(into: &registry)

        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        try await registration.uploadIfNeeded()

        #expect(steps.map(\.id) == ["push-registration"])
        #expect(report.isComplete)
        #expect(await registration.deviceToken == nil)
        #expect(store.load("notifications.device-token") == nil)
        #expect(server.attempts == [tokenHex])

        try await registration.update(deviceToken: token)
        #expect(server.attempts == [tokenHex, tokenHex])
    }

    @Test func hexHasTwoLowercaseDigitsAByte() {
        #expect(PushRegistration.hex(Data()) == "")
        #expect(PushRegistration.hex(Data([0x0F, 0xF0, 0x9A])) == "0ff09a")
        #expect(PushRegistration.hex(Data(0 ... 255)).count == 512)
    }
}
