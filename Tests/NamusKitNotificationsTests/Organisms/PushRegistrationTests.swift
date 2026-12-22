import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

@Suite("Push registration")
struct PushRegistrationTests {
    let store = InMemoryKeyValueStore()
    let server = TokenServer()

    func makeRegistration(store: (any KeyValueStore)? = nil, log: Log = .disabled) -> PushRegistration {
        PushRegistration(store: store ?? self.store, log: log) { [server] token in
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

    @Test func theWipeStepAsksTheServerToForgetTheTokenThenForgetsItUntilHandedInAgain() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        var registry = Registry()
        registration.register(into: &registry, timeLimit: .seconds(5))

        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        try await registration.uploadIfNeeded()

        #expect(steps.map(\.id) == ["push-registration"])
        #expect(steps.map(\.phase) == [.erase])
        #expect(steps.map(\.timeLimit) == [.seconds(5)])
        #expect(report.isComplete)
        #expect(server.unregistered == [tokenHex])
        #expect(server.tokens.isEmpty)
        #expect(await registration.deviceToken == nil)
        #expect(store.load("notifications.device-token") == nil)
        #expect(server.attempts == [tokenHex])

        try await registration.update(deviceToken: token)
        #expect(server.attempts == [tokenHex, tokenHex])
    }

    @Test func theWipeStepAsksTheServerToForgetTheOldTokenAndTheNewOne() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        server.failNext()
        try? await registration.update(deviceToken: newToken)
        var registry = Registry()
        registration.register(into: &registry)

        _ = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()

        #expect(server.unregistered == [tokenHex, newTokenHex])
    }

    @Test func anUploadUnderWayCantReachTheServerAfterTheWipeStep() async throws {
        let registration = makeRegistration()
        server.holdUploads()
        let uploading = Task { try await registration.update(deviceToken: token) }
        await server.waitForHeldUploads(1)
        var registry = Registry()
        registration.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())

        let report = Task { await wipe.run() }
        await registration.waitForJoins(1)
        server.letUploadsThrough()

        #expect(await report.value.isComplete)
        _ = try? await uploading.value
        #expect(server.tokens.isEmpty)
        #expect(server.attempts == [tokenHex])
        #expect(await registration.deviceToken == nil)
    }

    @Test func aWipeInALaterLaunchAsksTheServerToForgetTheTokenAnEarlierLaunchUploaded() async throws {
        try await makeRegistration().update(deviceToken: token)

        // The next launch wipes before the system hands the token in again.
        let relaunched = makeRegistration()
        let report = await wipe(relaunched)

        #expect(report.isComplete)
        #expect(server.unregistered == [tokenHex])
        #expect(server.tokens.isEmpty)
        #expect(store.load("notifications.device-token") == nil)
    }

    @Test func whenTheServerCantBeAskedTheWipeEndsAndTheNextLaunchAsksBeforeUploading() async throws {
        try await makeRegistration().update(deviceToken: token)
        server.failNextUnregister()

        let report = await wipe(makeRegistration())
        #expect(report.isComplete)
        #expect(server.unregistered.isEmpty)

        // At the next launch, the token handed in goes only once the server has forgotten the one before the wipe.
        let relaunched = makeRegistration()
        try await relaunched.update(deviceToken: newToken)
        #expect(server.unregistered == [tokenHex])
        #expect(server.tokens == [newTokenHex])
        try await makeRegistration().uploadIfNeeded()
        #expect(server.unregistered == [tokenHex])
    }

    @Test func noUploadGoesWhileTheServerStillHasToForgetATokenFromBeforeAWipe() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        server.failNextUnregister(2)
        _ = await wipe(registration)

        await #expect(throws: TestFailure.self) { try await registration.update(deviceToken: newToken) }
        #expect(server.attempts == [tokenHex])

        try await registration.uploadIfNeeded()
        #expect(server.unregistered == [tokenHex])
        #expect(server.tokens == [newTokenHex])
    }

    @Test func theWipeAsksTheServerToForgetATokenWhoseUploadItStopped() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        server.holdUploads()
        let uploading = Task { try await registration.update(deviceToken: newToken) }
        await server.waitForHeldUploads(1)
        // The token changes again while the newer one is on its way.
        let third = Data(repeating: 0x07, count: 32)
        let waiting = Task { try await registration.update(deviceToken: third) }
        await registration.waitForJoins(1)

        let report = Task { await wipe(registration) }
        await registration.waitForJoins(2)
        server.letUploadsThrough()

        #expect(await report.value.isComplete)
        _ = await uploading.result
        _ = await waiting.result
        #expect(Set(server.unregistered) == [tokenHex, newTokenHex, String(repeating: "07", count: 32)])
        #expect(server.tokens.isEmpty)
    }

    @Test func withoutAnUnregisterCallTheWipeStepOnlyForgets() async throws {
        let registration = PushRegistration(store: store) { [server] token in
            try await server.upload(token)
        }
        try await registration.update(deviceToken: token)
        var registry = Registry()
        registration.register(into: &registry)

        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run()

        #expect(report.isComplete)
        #expect(server.unregistered.isEmpty)
        #expect(await registration.deviceToken == nil)
    }
}

extension PushRegistrationTests {
    /// Runs a data wipe made of `registration`'s step.
    func wipe(_ registration: PushRegistration) async -> DataWipe.Report {
        var registry = Registry()
        registration.register(into: &registry)
        return await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()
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
