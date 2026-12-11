import Foundation
import NamusKitCore
import NamusKitTesting
import Testing
@testable import NamusKitApp

/// Starting a running app again retries the modules that didn't start, while the app, and the root's content, carry
/// on.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct AppModelRetryTests: ModuleTesting {
    let journal = Journal()
    let clock = ManualClock()

    @Test("A retry keeps the app running, and the root on its content, when no required module is retried")
    func retryKeepsRunning() async throws {
        let attempts = Box<Int>(0)
        let gate = Gate()
        let began = Gate()
        let model = model([
            module("steady"),
            module("flaky") { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 { throw TestFailure.refused }
                began.open()
                try await gate.wait()
            }
        ], requiredModules: ["steady"])
        await model.start()
        #expect(RootScreen(model) == .content)
        let retry = Task { await model.start() }
        try await began.wait()
        #expect(model.phase == .running)
        #expect(model.statuses["flaky"] == .starting)
        #expect(model.progress.currentModule == "flaky")
        #expect(RootScreen(model) == .content)
        gate.open()
        await retry.value
        #expect(model.failures.isEmpty)
        #expect(RootScreen(model) == .content)
    }

    @Test("A retry of a required module shows the progress ring until it has started")
    func retryRequired() async throws {
        let attempts = Box<Int>(0)
        let gate = Gate()
        let began = Gate()
        let model = model([
            module("needed") { _ in
                let attempt = (attempts.current ?? 0) + 1
                attempts.set(attempt)
                if attempt == 1 { throw TestFailure.refused }
                began.open()
                try await gate.wait()
            }
        ], requiredModules: ["needed"])
        await model.start()
        #expect(RootScreen(model) == .failure(canRetry: true))
        let retry = Task { await model.start() }
        try await began.wait()
        #expect(model.phase == .running)
        #expect(RootScreen(model) == .progress)
        gate.open()
        await retry.value
        #expect(RootScreen(model) == .content)
    }
}
