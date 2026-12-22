import Foundation
import NamusKitCore
import Testing
@testable import NamusKitNotifications

// The push registration's data-wipe step: it asks the server to forget every token it knows of, and never holds the
// wipe up for a server that's slow or can't be reached.

extension PushRegistrationTests {
    @Test func theWipeStepAsksTheServerToForgetTheTokenThenForgetsItUntilHandedInAgain() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        var registry = Registry()
        registration.register(into: &registry)

        let steps = registry.entries(of: DataWipe.Step.self)
        let report = await DataWipe(steps: steps, journal: InMemoryKeyValueStore()).run()
        try await registration.uploadIfNeeded()

        #expect(steps.map(\.id) == ["push-registration"])
        #expect(steps.map(\.phase) == [.erase])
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

    /// A server slow to answer, as behind a captive portal, on a weak network or while it's down, mustn't leave the
    /// wipe pending: the step stops waiting at its own limit, and the request to forget carries on.
    @Test(.timeLimit(.minutes(1)))
    func aServerSlowToForgetTheTokenDoesntHoldTheWipeUp() async throws {
        let registration = makeRegistration()
        try await registration.update(deviceToken: token)
        server.holdUnregisters()
        var registry = Registry()
        registration.register(into: &registry, timeLimit: .seconds(10))
        let steps = registry.entries(of: DataWipe.Step.self)
        let wipe = DataWipe(steps: steps, journal: InMemoryKeyValueStore(), clock: clock)

        let report = Task { await wipe.run() }
        await server.waitForHeldUnregisters(1)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))

        #expect(await report.value.isComplete)
        #expect(steps.map(\.timeLimit) == [nil])
        #expect(server.unregistered.isEmpty)
        #expect(store.load("notifications.device-token") != nil)

        server.letUnregistersThrough()
        try await registration.uploadIfNeeded()
        #expect(server.unregisterAttempts == [tokenHex])
        #expect(server.unregistered == [tokenHex])
        #expect(store.load("notifications.device-token") == nil)
    }

    /// An upload the step stops, but that goes on all the same, doesn't hold the wipe up either: the server is asked
    /// to forget its token once it ends.
    @Test(.timeLimit(.minutes(1)))
    func anUploadThatWontStopDoesntHoldTheWipeUp() async throws {
        let registration = makeRegistration()
        server.holdUploads()
        let uploading = Task { try await registration.update(deviceToken: token) }
        await server.waitForHeldUploads(1)
        var registry = Registry()
        registration.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())

        let report = Task { await wipe.run() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        #expect(await report.value.isComplete)

        server.letUploadsThrough()
        _ = try? await uploading.value
        try await registration.uploadIfNeeded()
        #expect(server.received == [tokenHex])
        #expect(server.unregistered == [tokenHex])
        #expect(server.tokens.isEmpty)
        #expect(await registration.deviceToken == nil)
    }

    @Test func withoutAnUnregisterCallTheWipeStepOnlyForgets() async throws {
        let registration = PushRegistration(store: store, clock: clock) { [server] token in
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

    /// Runs a data wipe made of `registration`'s step.
    func wipe(_ registration: PushRegistration) async -> DataWipe.Report {
        var registry = Registry()
        registration.register(into: &registry)
        return await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore()).run()
    }
}
