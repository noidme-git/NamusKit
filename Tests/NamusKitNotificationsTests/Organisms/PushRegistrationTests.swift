import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
@testable import NamusKitNotifications

@Suite("Push registration")
struct PushRegistrationTests {
    let store = InMemoryKeyValueStore()
    let server = TokenServer()
    let clock = ManualClock()

    func makeRegistration(store: (any KeyValueStore)? = nil, log: Log = .disabled) -> PushRegistration {
        PushRegistration(store: store ?? self.store, clock: clock, log: log) { [server] token in
            try await server.upload(token)
        } unregister: { [server] token in
            try await server.unregister(token)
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
        await registration.waitForJoins(2)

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
        await registration.waitForJoins(1)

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

    /// A store that doesn't keep what's saved, such as one protected while the device is locked, mustn't make the
    /// registration upload the same token again and again.
    @Test func aStoreThatDropsWritesCostsOneUploadPerToken() async throws {
        let registration = makeRegistration(store: DropsWritesStore())

        try await registration.update(deviceToken: token)
        try await registration.update(deviceToken: token)
        try await registration.uploadIfNeeded()

        #expect(server.attempts == [tokenHex])
    }
}

/// A store that keeps nothing it's given, as a store protected while the device is locked can't.
private struct DropsWritesStore: KeyValueStore {
    func load(_ key: String) -> Data? {
        nil
    }

    func save(_ data: Data, to key: String) {}

    func remove(_ key: String) {}
}
