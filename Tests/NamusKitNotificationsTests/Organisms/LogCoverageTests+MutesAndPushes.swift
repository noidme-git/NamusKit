import Foundation
import NamusKitCore
import NamusKitCoreTesting
import Testing
import UserNotifications
@testable import NamusKitNotifications

// The log coverage of the mute list, the push registration and the push rewriter.

extension LogCoverageTests {
    // MARK: Mutes

    @Test func aMuteListLogsMutesUnmutesAndWhatTheyDecide() throws {
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock, log: log)
        try mutes.mute("chat-9")
        try mutes.mute("chat-7", for: MuteLength(.seconds(3_600)))
        try mutes.mute("chat-8", for: MuteLength(.seconds(-1)))
        #expect(mutes.effect(on: .message(thread: "chat-9")) == .holdBack)
        try mutes.unmute("chat-9")
        date.advance(by: 3_601)
        #expect(!mutes.isMuted("chat-7"))
        try mutes.removeAll()

        let category = "notifications.mutes"
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Muted thread \(token("chat-9")) until unmuted"),
            Written(.info, category, "Muted thread \(token("chat-7")) for 3600.0 seconds"),
            Written(.debug, category, "Unmuting thread \(token("chat-8")) in place of muting it for no time"),
            Written(.info, category, "Unmuted thread \(token("chat-8"))"),
            Written(.debug, category, "The mute on thread \(token("chat-9")) decides: holdBack"),
            Written(.info, category, "Unmuted thread \(token("chat-9"))"),
            Written(.debug, category, "Tidied away the ended mute on thread \(token("chat-7"))"),
            Written(.info, category, "Unmuted every thread and person")
        ])
        expectNothingPersonal()
    }

    @Test func aMuteListLogsPeopleMutedAndWhatTheirMutesDecide() throws {
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock, log: log)
        try mutes.mute(PersonID.ada)
        try mutes.mute(PersonID.sam, for: MuteLength(.seconds(60)))
        try mutes.mute("chat-7")
        #expect(mutes.effect(on: .message(thread: "chat-ada", person: .ada)) == .holdBack)
        #expect(mutes.effect(on: .message(thread: "chat-7", person: .ada)) == .holdBack)
        try mutes.unmute(PersonID.ada)
        date.advance(by: 61)
        #expect(!mutes.isMuted(PersonID.sam))

        let category = "notifications.mutes"
        let ada = token(PersonID.ada.rawValue)
        let sam = token(PersonID.sam.rawValue)
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Muted person \(ada) until unmuted"),
            Written(.info, category, "Muted person \(sam) for 60.0 seconds"),
            Written(.info, category, "Muted thread \(token("chat-7")) until unmuted"),
            Written(.debug, category, "The mute on person \(ada) decides: holdBack"),
            Written(
                .debug,
                category,
                "The mutes on thread \(token("chat-7")) and person \(ada) decide: holdBack"
            ),
            Written(.info, category, "Unmuted person \(ada)"),
            Written(.debug, category, "Tidied away the ended mute on person \(sam)")
        ])
        expectNothingPersonal()
    }

    @Test func aMuteListLogsWhatItCantReadSaveOrRemove() throws {
        let store = FailingFileStore()
        let mutes = MuteList(store: store, now: date.clock, log: log)
        try mutes.mute("chat-7", for: MuteLength(.seconds(60)))
        try store.save(Data("not a mute".utf8), to: mutes.path(for: .thread("chat-8")))
        #expect(!mutes.isMuted("chat-8"))
        date.advance(by: 61)
        store.failsRemoving = true
        #expect(!mutes.isMuted("chat-7"))
        #expect(throws: CoreError.self) { try mutes.unmute("chat-7") }
        #expect(throws: CoreError.self) { try mutes.removeAll() }
        store.failsSaving = true
        #expect(throws: CoreError.self) { try mutes.mute("chat-9") }
        store.failsLoading = true
        #expect(!mutes.isMuted("chat-7"))

        let category = "notifications.mutes"
        let id = token("chat-7")
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Muted thread \(id) for 60.0 seconds"),
            Written(.warning, category, "Couldn't decode a mute, so it counts as not muted"),
            Written(.warning, category, "Couldn't tidy away the ended mute on thread \(id): CoreError.outOfSpace"),
            Written(.error, category, "Couldn't unmute thread \(id): CoreError.outOfSpace"),
            Written(.error, category, "Couldn't unmute every thread and person: CoreError.outOfSpace"),
            Written(.error, category, "Couldn't mute thread \(token("chat-9")): CoreError.outOfSpace"),
            Written(.warning, category, "Couldn't read a mute, so it counts as not muted: CoreError.deviceLocked")
        ])
        expectNothingPersonal()
    }

    // MARK: Push registration

    @Test func aPushRegistrationLogsTokensUploadsAndWhatItSkips() async throws {
        let server = TokenServer()
        let store = InMemoryKeyValueStore()
        let registration = makeRegistration(server: server, store: store)
        let deviceToken = Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFF])
        let hex = "0001abcdef7f80ff"

        try await registration.uploadIfNeeded()
        server.failNext()
        await #expect(throws: TestFailure.self) { try await registration.update(deviceToken: deviceToken) }
        try await registration.update(deviceToken: deviceToken)
        try await registration.update(deviceToken: Data())
        await registration.forgetUploadedToken()

        let category = "notifications.push-registration"
        let id = token(hex)
        #expect(sink.entries.map(Written.init) == [
            Written(
                .debug,
                category,
                "Read the device tokens saved before: one uploaded: false, for the server to forget: 0"
            ),
            Written(.debug, category, "Not uploading: there's no device token yet"),
            Written(.info, category, "Got a new device token \(id)"),
            Written(.info, category, "Uploading the device token \(id)"),
            Written(.error, category, "Couldn't upload the device token \(id): TestFailure"),
            Written(.debug, category, "Got the same device token \(id)"),
            Written(.info, category, "Uploading the device token \(id)"),
            Written(.info, category, "Uploaded the device token \(id)"),
            Written(.debug, category, "The device token \(id) is up to date on the server"),
            Written(.warning, category, "Ignored an empty device token"),
            Written(.info, category, "Forgot which device token was uploaded: the next check uploads it again")
        ])
        expectNothingPersonal()
    }

    @Test func aPushRegistrationLogsUploadsItJoinsAndTokensItForgets() async throws {
        let server = TokenServer()
        let registration = makeRegistration(server: server, store: InMemoryKeyValueStore())
        let deviceToken = Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFF])
        let id = token("0001abcdef7f80ff")
        server.holdUploads()
        let first = Task { try await registration.update(deviceToken: deviceToken) }
        await server.waitForHeldUploads(1)
        let joining = Task { try await registration.uploadIfNeeded() }
        await registration.waitForJoins(1)
        server.letUploadsThrough()
        try await first.value
        try await joining.value

        server.holdUploads()
        await registration.forgetUploadedToken()
        let again = Task { try await registration.uploadIfNeeded() }
        await server.waitForHeldUploads(1)
        var registry = Registry()
        registration.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = Task { await wipe.run() }
        // The wipe's step asks the server to forget the token once the upload it stopped has ended.
        await registration.waitForJoins(2)
        server.letUploadsThrough()
        #expect(await report.value.isComplete)
        _ = await again.result

        let category = "notifications.push-registration"
        expectEntry(.debug, category, "Joined the upload of \(id) under way")
        expectEntry(.debug, category, "Cancelling the upload under way before forgetting the device token")
        expectEntry(.debug, category, "Not uploading: the device token is being forgotten")
        expectEntry(.debug, category, "Uploaded \(id), but it was forgotten meanwhile: not counting it as uploaded")
        expectEntry(.info, category, "Asked the server to forget the device token \(id)")
        expectEntry(.info, category, "Forgot the device token")
        expectNothingPersonal()
    }

    @Test func aPushRegistrationLogsANewerTokenWaitingForAnOlderOne() async throws {
        let server = TokenServer()
        let registration = makeRegistration(server: server, store: InMemoryKeyValueStore())
        let older = "0001abcdef7f80ff"
        let newer = "0001abcdef7f80fe"
        let olderToken = Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFF])
        let newerToken = Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFE])
        server.holdUploads()
        let first = Task { try await registration.update(deviceToken: olderToken) }
        await server.waitForHeldUploads(1)
        // Handed in while the older one is on its way: it waits for that upload, then goes.
        let second = Task { try await registration.update(deviceToken: newerToken) }
        await registration.waitForJoins(1)
        server.letUploadsThrough()
        try await first.value
        try await second.value
        #expect(server.received == [older, newer])

        let category = "notifications.push-registration"
        expectEntry(.debug, category, "Waiting for the upload of an older token before sending \(token(newer))")
        expectEntry(.info, category, "Uploaded the device token \(token(newer))")
        #expect(sink.entries.allSatisfy { !$0.message.contains(newer) })
        expectNothingPersonal()
    }

    @Test func aPushRegistrationLogsATokenItCouldntGetForgottenAndAsksAgain() async throws {
        let server = TokenServer()
        let store = InMemoryKeyValueStore()
        try await makeRegistration(server: server, store: store)
            .update(deviceToken: Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFF]))
        server.failNextUnregister()
        let relaunched = makeRegistration(server: server, store: store)
        var registry = Registry()
        relaunched.register(into: &registry)
        let report = await DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
            .run()
        #expect(report.isComplete)
        try await relaunched.uploadIfNeeded()

        let category = "notifications.push-registration"
        let id = token("0001abcdef7f80ff")
        expectEntry(
            .debug,
            category,
            "Read the device tokens saved before: one uploaded: true, for the server to forget: 0"
        )
        expectEntry(.error, category, "Couldn't ask the server to forget the device token \(id): TestFailure")
        expectEntry(
            .notice,
            category,
            "The server is asked to forget the device token again before the next upload, in any launch"
        )
        expectEntry(.info, category, "Asked the server to forget the device token \(id)")
        expectNothingPersonal()
    }

    @Test func aPushRegistrationLogsAWipeThatStopsWaitingForTheServer() async throws {
        let server = TokenServer()
        let clock = ManualClock()
        let registration = makeRegistration(server: server, store: InMemoryKeyValueStore(), clock: clock)
        try await registration.update(deviceToken: Data([0x00, 0x01, 0xAB, 0xCD, 0xEF, 0x7F, 0x80, 0xFF]))
        server.holdUnregisters()
        var registry = Registry()
        registration.register(into: &registry)
        let wipe = DataWipe(steps: registry.entries(of: DataWipe.Step.self), journal: InMemoryKeyValueStore())
        let report = Task { await wipe.run() }
        await server.waitForHeldUnregisters(1)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(10))
        #expect(await report.value.isComplete)
        server.letUnregistersThrough()
        try await registration.uploadIfNeeded()

        let category = "notifications.push-registration"
        expectEntry(.notice, category, """
            Stopped waiting for the server after 10.0 seconds: it's asked to forget the device token while the app \
            runs, and before the next upload, in any launch
            """)
        expectEntry(.info, category, "Asked the server to forget the device token \(token("0001abcdef7f80ff"))")
        expectNothingPersonal()
    }

    // MARK: Rewriting pushes

    @Test func aPushRewriterLogsEachPushAndHowItWasShown() async throws {
        let mutes = MuteList(store: InMemoryFileStore(), now: date.clock)
        try mutes.mute("chat-9")
        let changing = PushContentRewriter(mutes: mutes, log: log) { push in
            guard push.content.threadIdentifier != "chat-8" else { return nil }
            var content = push.content
            content.title = "Sam"
            return content
        }
        let failing = PushContentRewriter(log: log) { _ in throw TestFailure() }
        let handed = HandedContent()

        await changing.begin(makePush(id: "push-1", thread: "chat-7"), contentHandler: handed.handler).value
        await changing.begin(makePush(id: "push-2", thread: "chat-8"), contentHandler: handed.handler).value
        await changing.begin(makePush(id: "push-3", thread: "chat-9"), contentHandler: handed.handler).value
        await failing.begin(makePush(id: "push-4", thread: "chat-7"), contentHandler: handed.handler).value

        let category = "notifications.push-content"
        #expect(sink.entries.map(Written.init) == [
            Written(.info, category, "Changing push \(token("push-1"))"),
            Written(.debug, category, "Showed push \(token("push-1")) changed"),
            Written(.info, category, "Changing push \(token("push-2"))"),
            Written(.debug, category, "Showed push \(token("push-2")) as it came"),
            Written(.info, category, "Changing push \(token("push-3"))"),
            Written(.debug, category, "Showing push \(token("push-3")) quietly: its thread is muted"),
            Written(.debug, category, "Showed push \(token("push-3")) changed"),
            Written(.info, category, "Changing push \(token("push-4"))"),
            Written(
                .warning,
                category,
                "Showing push \(token("push-4")) as it came: changing it failed with TestFailure"
            ),
            Written(.debug, category, "Showed push \(token("push-4")) as it came")
        ])
        expectNothingPersonal()
    }

    @Test func aPushRewriterLogsWhenTimeRunsOut() async throws {
        let (started, start) = AsyncStream<Void>.makeStream()
        let (never, keepWaiting) = AsyncStream<Void>.makeStream()
        let rewriter = PushContentRewriter(log: log) { _ in
            start.yield()
            for await _ in never {}
            _ = keepWaiting
            return nil
        }
        rewriter.deliverUnchanged()
        let changing = rewriter.begin(makePush(id: "push-1", thread: "chat-7"), contentHandler: HandedContent().handler)
        var starts = started.makeAsyncIterator()
        _ = await starts.next()
        rewriter.deliverUnchanged()
        await changing.value

        let category = "notifications.push-content"
        #expect(sink.entries.map(Written.init) == [
            Written(.debug, category, "The time to change pushes ran out with none being changed"),
            Written(.info, category, "Changing push \(token("push-1"))"),
            Written(.debug, category, "Showed push \(token("push-1")) as it came"),
            Written(.notice, category, "Showed 1 push(es) as they came: the time to change them ran out")
        ])
        expectNothingPersonal()
    }

    /// A registration that uploads to and unregisters from `server`, logging to the test's log, and times the wipe
    /// step's wait on `clock`.
    func makeRegistration(
        server: TokenServer,
        store: any KeyValueStore,
        clock: ManualClock = ManualClock()
    ) -> PushRegistration {
        PushRegistration(store: store, clock: clock, log: log) { token in
            try await server.upload(token)
        } unregister: { token in
            try await server.unregister(token)
        }
    }

    /// A push in `thread`, with words the messages must not show.
    func makePush(id: String, thread: String) -> UNNotificationRequest {
        let content = UNMutableNotificationContent()
        content.title = "Secret"
        content.body = "Lunch?"
        content.threadIdentifier = thread
        return UNNotificationRequest(identifier: id, content: content, trigger: nil)
    }
}
