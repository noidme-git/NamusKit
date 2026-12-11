import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// The app model starts modules in their order within their time limits, keeps the app running when one fails,
/// retries, and stops what started in reverse.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelLifecycleTests {
    let journal = Journal()
    let clock = ManualClock()

    func module(
        _ id: ModuleID,
        needs dependencies: [Dependency] = [],
        provides capabilities: [AnyCapability] = [],
        body: @escaping @Sendable (any ModuleContext) async throws -> Void = { _ in },
        stopBody: @escaping @Sendable () async -> Void = {}
    ) -> TestModule {
        TestModule(
            id: id,
            dependencies: dependencies,
            capabilities: capabilities,
            journal: journal,
            body: body,
            stopBody: stopBody
        )
    }

    func model(
        _ modules: [any Module],
        requiredModules: Set<ModuleID> = [],
        timeouts: ModuleTimeouts = ModuleTimeouts(),
        log: Log = .disabled
    ) -> AppModel {
        AppModel(modules: modules, requiredModules: requiredModules, timeouts: timeouts, clock: clock, log: log)
    }

    // MARK: Starting

    @Test("Modules register and start in dependency order, and the app runs")
    func startsInOrder() async {
        let model = model([module("c", needs: [.module("b")]), module("b", needs: [.module("a")]), module("a")])
        #expect(model.order == ["a", "b", "c"])
        #expect(model.phase == .idle)
        #expect(journal.entries == ["register a", "register b", "register c"], "registered when the model is made")
        await model.start()
        #expect(journal.entries(startingWith: "start") == ["start a", "start b", "start c"])
        #expect(model.phase == .running)
        #expect(model.statuses == ["a": .started(duration: .zero), "b": .started(duration: .zero), "c": .started(duration: .zero)])
        #expect(model.failures.isEmpty)
        #expect(model.progress == StartupProgress(settledCount: 3, totalCount: 3))
    }

    @Test("A module's start duration is measured on the model's clock")
    func durations() async {
        let gate = Gate()
        let model = model([module("slow") { _ in try await gate.wait() }])
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        #expect(model.statuses["slow"] == .starting)
        #expect(model.progress.currentModule == "slow")
        clock.advance(by: .seconds(2))
        await clock.waitForSleepers(count: 1)
        gate.open()
        await startup.value
        #expect(model.statuses["slow"] == .started(duration: .seconds(2)))
        #expect(model.progress.currentModule == nil)
    }

    @Test("A failed module is marked with its error, everything that needs it is unavailable, and the rest runs")
    func failureSpreads() async {
        let model = model([
            module("a") { _ in throw TestFailure.refused },
            module("b", needs: [.module("a")]),
            module("c", needs: [.module("b")]),
            module("free"),
        ])
        await model.start()
        #expect(model.phase == .running)
        #expect(journal.entries(startingWith: "start") == ["start a", "start free"])
        #expect(model.failures == [
            ModuleFailure(module: "a", reason: .threw),
            ModuleFailure(module: "b", reason: .dependencyUnavailable("a")),
            ModuleFailure(module: "c", reason: .dependencyUnavailable("b")),
        ])
        #expect(model.failures.first?.error is TestFailure)
        #expect(model.statuses["free"]?.isStarted == true)
        #expect(model.blockingFailures.isEmpty)
    }

    @Test("A required module that doesn't run is a blocking failure")
    func blocking() async {
        let model = model([module("a") { _ in throw TestFailure.refused }, module("b")], requiredModules: ["a"])
        await model.start()
        #expect(model.blockingFailures.map(\.module) == ["a"])
    }

    @Test("A module whose optional dependency fails still starts, and finds the capability unavailable")
    func optionalDependency() async {
        let found = Box<AppError>()
        let model = model([
            module("payments", provides: [AnyCapability(Capability<Int>.number)]) { _ in throw TestFailure.refused },
            module("checkout", needs: [.capability(Capability<Int>.number).optional]) { context in
                do {
                    _ = try context.value(for: Capability<Int>.number)
                } catch {
                    found.set(error)
                }
            },
        ])
        await model.start()
        #expect(model.statuses["checkout"]?.isStarted == true)
        #expect(found.current == .capabilityUnavailable("number"))
    }

    @Test("A capability with many providers needs one of them running, and reads those that are, in order")
    func manyProviders() async {
        let read = Box<[Int]>()
        let numbers = AnyCapability(Capability<Int>.numbers)
        let model = model([
            module("reader", needs: [.capability(Capability<Int>.numbers)]) { context in
                read.set(try context.values(for: Capability<Int>.numbers))
            },
            module("one", provides: [numbers]) { context in try context.provide(1, for: .numbers) },
            module("two", provides: [numbers]) { _ in throw TestFailure.refused },
            module("three", provides: [numbers]) { context in try context.provide(3, for: .numbers) },
        ])
        await model.start()
        #expect(model.statuses["reader"]?.isStarted == true)
        #expect(read.current == [1, 3])
    }

    @Test("A capability with many providers, none of them running, leaves its dependents unavailable")
    func noProviderRunning() async {
        let numbers = AnyCapability(Capability<Int>.numbers)
        let model = model([
            module("reader", needs: [.capability(Capability<Int>.numbers)]),
            module("one", provides: [numbers]) { _ in throw TestFailure.refused },
            module("two", provides: [numbers]) { _ in throw TestFailure.refused },
        ])
        await model.start()
        #expect(model.statuses["reader"] == .failed(ModuleFailure(module: "reader", reason: .dependencyUnavailable("one"))))
    }

    @Test("A module that starts without providing what it declared fails, and is stopped")
    func capabilityNotProvided() async {
        let model = model([module("payments", provides: [AnyCapability(Capability<Int>.number)])])
        await model.start()
        #expect(model.failures == [ModuleFailure(module: "payments", reason: .capabilityNotProvided("number"))])
        #expect(journal.entries(startingWith: "stop") == ["stop payments"])
    }

    @Test("A module that reads what it didn't declare fails with the error that says so")
    func undeclaredRead() async {
        let model = model([module("a") { context in _ = try context.value(for: Capability<Int>.number) }])
        await model.start()
        #expect(model.failures.first?.error as? AppError == .undeclaredDependency(capability: "number", module: "a"))
    }

    @Test("What a failed module provided before failing is withdrawn")
    func withdrawn() async {
        let read = Box<[Int]>()
        let model = model([
            module("one", provides: [AnyCapability(Capability<Int>.numbers)]) { context in
                try context.provide(1, for: .numbers)
                throw TestFailure.refused
            },
            module("reader", needs: [.capability(Capability<Int>.numbers).optional]) { context in
                read.set(try context.values(for: Capability<Int>.numbers))
            },
        ])
        await model.start()
        #expect(read.current == [])
    }

    @Test("A module still starting at its limit is cancelled and failed, and the next one starts")
    func timeout() async {
        let model = model(
            [module("slow") { _ in try await Gate().wait() }, module("after", needs: [.module("slow")]), module("next")],
            timeouts: ModuleTimeouts(start: .seconds(5), startOverrides: ["next": .seconds(1)])
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await startup.value
        #expect(model.failures == [
            ModuleFailure(module: "slow", reason: .timedOut(after: .seconds(5))),
            ModuleFailure(module: "after", reason: .dependencyUnavailable("slow")),
        ])
        #expect(model.statuses["next"]?.isStarted == true)
        #expect(model.phase == .running)
    }

    @Test("A module that ignores cancellation can't hold up start-up, or provide once it's failed")
    func ignoresCancellation() async throws {
        let gate = Gate()
        let finished = Gate()
        let late = Box<AppError>()
        let model = model(
            [module("stubborn", provides: [AnyCapability(Capability<Int>.number)]) { context in
                await gate.waitIgnoringCancellation()
                do {
                    try context.provide(1, for: .number)
                } catch {
                    late.set(error)
                }
                finished.open()
            }],
            timeouts: ModuleTimeouts(start: .seconds(1))
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(1))
        await startup.value
        #expect(model.phase == .running)
        gate.open()
        try await finished.wait()
        #expect(late.current == .capabilityUnavailable("number"))
    }

    @Test("Starting again tries the modules that didn't start, and those that needed them")
    func retry() async {
        let attempts = Box<Int>(0)
        let model = model([
            module("flaky") { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 { throw TestFailure.refused }
            },
            module("after", needs: [.module("flaky")]),
            module("steady"),
        ], requiredModules: ["flaky"])
        await model.start()
        #expect(model.blockingFailures.count == 1)
        await model.start()
        #expect(model.failures.isEmpty)
        #expect(journal.entries(startingWith: "start") == ["start flaky", "start steady", "start flaky", "start after"])
        #expect(model.progress == StartupProgress(settledCount: 2, totalCount: 2))
    }

    @Test("Starting while start-up is under way waits for it, and starts nothing twice")
    func concurrentStarts() async {
        let gate = Gate()
        let model = model([module("a") { _ in try await gate.wait() }, module("b")])
        let first = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        let second = Task { await model.start() }
        gate.open()
        await first.value
        await second.value
        #expect(journal.entries(startingWith: "start") == ["start a", "start b"])
    }

    @Test("A context gives the module the app's registrations, clock, activity and log")
    func context() async {
        let seen = Box<String>()
        let sink = InMemoryLogSink()
        let model = model(
            [
                TestModule(id: "routes", routes: [RouteHandler("home", path: "") { _ in }], journal: journal),
                module("reader") { context in
                    let routes = context.registry.entries(of: RouteHandler.self).map(\.id)
                    seen.set("\(context.module) \(routes) \(context.sceneActivity) \(context.stopwatch.elapsed)")
                    context.log.info("hello")
                },
            ],
            log: testLog(sink)
        )
        await model.start()
        #expect(seen.current == "reader [\"home\"] background 0.0 seconds")
        #expect(sink.entries.contains { $0.category == "test" && $0.message == "hello" })
    }

    // MARK: Misconfigured

    @Test("Modules that don't fit together leave the model misconfigured, and nothing registers or starts")
    func misconfigured() async {
        let model = model([module("a", needs: [.module("b")]), module("b", needs: [.module("a")])])
        #expect(model.phase == .misconfigured(.dependencyCycle(["a", "b", "a"])))
        #expect(model.order == ["a", "b"])
        await model.start()
        await model.stop()
        #expect(journal.entries.isEmpty)
        #expect(model.phase == .misconfigured(.dependencyCycle(["a", "b", "a"])))
    }

    @Test("A required module the app doesn't have is a misconfiguration")
    func unknownRequired() {
        let model = model([module("a")], requiredModules: ["ghost"])
        #expect(model.phase == .misconfigured(.missingModule("ghost", requiredBy: nil)))
    }

    @Test("Routes that clash, or can't be used, are a misconfiguration")
    func badRoutes() {
        let home = RouteHandler("home", path: "") { _ in }
        let clash = AppModel(
            modules: [TestModule(id: "a", routes: [home], journal: journal)],
            routes: [RouteHandler("home", path: "other") { _ in }],
            clock: clock
        )
        #expect(clash.phase == .misconfigured(.duplicateRoute("home")))
        let broken = AppModel(modules: [], routes: [RouteHandler("broken", path: "a/{id}") { _ in }], clock: clock)
        #expect(broken.phase == .misconfigured(.invalidRoute("broken")))
    }

    // MARK: Stopping

    @Test("Stopping stops what started, in reverse, and leaves failures as they were")
    func stops() async {
        let model = model([
            module("a"),
            module("b", needs: [.module("a")]),
            module("broken") { _ in throw TestFailure.refused },
            module("c", needs: [.module("b")]),
        ])
        await model.start()
        await model.stop()
        #expect(journal.entries(startingWith: "stop") == ["stop c", "stop b", "stop a"])
        #expect(model.phase == .stopped)
        #expect(model.statuses["a"] == .stopped)
        #expect(model.statuses["broken"] == .failed(ModuleFailure(module: "broken", reason: .threw)))
        await model.stop()
        #expect(journal.entries(startingWith: "stop").count == 3, "stopping again does nothing")
    }

    @Test("A module still stopping at its limit is left behind, and the others stop")
    func stopTimeout() async {
        let model = model(
            [module("a"), module("stuck", stopBody: { await Gate().waitIgnoringCancellation() })],
            timeouts: ModuleTimeouts(stop: .seconds(3))
        )
        await model.start()
        let shutdown = Task { await model.stop() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(3))
        await shutdown.value
        #expect(journal.entries(startingWith: "stop") == ["stop stuck", "stop a"])
        #expect(model.statuses["stuck"] == .stopped)
        #expect(model.phase == .stopped)
    }

    @Test("Stopping during start-up cancels the module starting, leaves the rest waiting, and stops what started")
    func stopDuringStartup() async throws {
        let began = Gate()
        let model = model([
            module("first"),
            module("second") { _ in
                began.open()
                try await Gate().wait()
            },
            module("third"),
        ])
        let startup = Task { await model.start() }
        try await began.wait()
        await model.stop()
        await startup.value
        #expect(model.statuses["second"] == .failed(ModuleFailure(module: "second", reason: .cancelled)))
        #expect(model.statuses["third"] == .waiting)
        #expect(model.statuses["first"] == .stopped)
        #expect(model.phase == .stopped)
    }

    @Test("Starting after a stop starts everything again")
    func restart() async {
        let model = model([module("a"), module("b")])
        await model.start()
        await model.stop()
        await model.start()
        #expect(model.phase == .running)
        #expect(journal.entries(startingWith: "start") == ["start a", "start b", "start a", "start b"])
    }

    @Test("Stopping before starting does nothing")
    func stopIdle() async {
        let model = model([module("a")])
        await model.stop()
        #expect(model.phase == .idle)
        #expect(journal.entries(startingWith: "stop").isEmpty)
    }
}
