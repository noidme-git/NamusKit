import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// The app model starts modules in their order within their time limits, keeps the app running when one fails, and
/// retries.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelStartTests: ModuleTesting {
    let journal = Journal()
    let clock = ManualClock()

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
        let started = ModuleStatus.started(duration: .zero)
        #expect(model.statuses == ["a": started, "b": started, "c": started])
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
            module("free")
        ])
        await model.start()
        #expect(model.phase == .running)
        #expect(journal.entries(startingWith: "start") == ["start a", "start free"])
        #expect(model.failures == [
            ModuleFailure(module: "a", reason: .threw),
            ModuleFailure(module: "b", reason: .dependencyUnavailable("a")),
            ModuleFailure(module: "c", reason: .dependencyUnavailable("b"))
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
                do throws(AppError) {
                    _ = try context.value(for: Capability<Int>.number)
                } catch {
                    found.set(error)
                }
            }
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
            module("three", provides: [numbers]) { context in try context.provide(3, for: .numbers) }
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
            module("two", provides: [numbers]) { _ in throw TestFailure.refused }
        ])
        await model.start()
        let failure = ModuleFailure(module: "reader", reason: .dependencyUnavailable("one"))
        #expect(model.statuses["reader"] == .failed(failure))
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
            }
        ])
        await model.start()
        #expect(read.current == [])
    }

    @Test("A module still starting at its limit is cancelled and failed, and the next one starts")
    func timeout() async throws {
        let cancelled = Gate()
        let model = model(
            [
                module("slow") { _ in
                    do {
                        try await Gate().wait()
                    } catch {
                        cancelled.open()
                        throw error
                    }
                },
                module("after", needs: [.module("slow")]),
                module("next")
            ],
            timeouts: ModuleTimeouts(start: .seconds(5), startOverrides: ["next": .seconds(1)])
        )
        let startup = Task { await model.start() }
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await startup.value
        #expect(model.failures == [
            ModuleFailure(module: "slow", reason: .timedOut(after: .seconds(5))),
            ModuleFailure(module: "after", reason: .dependencyUnavailable("slow"))
        ])
        #expect(model.statuses["next"]?.isStarted == true)
        #expect(model.phase == .running)
        // The cancelled start hears its cancellation in its own time; start-up didn't wait for it.
        try await cancelled.wait()
    }

    @Test("A module that ignores cancellation can't hold up start-up, or provide once it's failed")
    func ignoresCancellation() async throws {
        let gate = Gate()
        let finished = Gate()
        let late = Box<AppError>()
        let model = model(
            [module("stubborn", provides: [AnyCapability(Capability<Int>.number)]) { context in
                await gate.waitIgnoringCancellation()
                do throws(AppError) {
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
            module("steady")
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
                module("writer"),
                module("reader") { context in
                    let notes = context.registry.entries(of: Note.self).map(\.id)
                    seen.set("\(context.module) \(notes) \(context.sceneActivity) \(context.stopwatch.elapsed)")
                    context.log.info("hello")
                }
            ],
            log: testLog(sink)
        )
        await model.start()
        #expect(seen.current == "reader [\"writer\", \"reader\"] background 0.0 seconds")
        #expect(sink.entries.contains { $0.category == "test" && $0.message == "hello" })
    }
}
