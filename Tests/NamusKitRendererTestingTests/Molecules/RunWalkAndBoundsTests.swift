import Foundation
import NamusKitLanguage
import NamusKitRendererTesting
import Testing

/// The two measurements no part of the kits makes on its own: the runs an app's action lists make, walked as the
/// runner runs them, and the least value of a bound the checker accepts, found by lowering it.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct RunWalkAndBoundsTests {
    @Test(arguments: ExampleProjects.names)
    func theWalkSeesEveryActionTheExampleWrites(_ name: String) async throws {
        let app = try await ExampleRun.app(name)
        #expect(try RunWalk(app: app).actionCount == RunWalk.writtenActions(in: ExampleProjects.contents(name)))
    }

    @Test func theWalkCountsARunAsTheRunnerRunsIt() async throws {
        // The shop's Add to Cart button: its `run`, then the list it runs, one deeper: a write, the request, the
        // longer of `then` (two writes) and `catch` (an alert), and `finally` (a write).
        #expect(RunWalk(app: try await ExampleRun.app("shop")).worst == RunWalk.Run(actions: 6, depth: 1))
        // The chat's Send button: a write, the capability, `then` or `catch` (one each), and `finally`.
        #expect(RunWalk(app: try await ExampleRun.app("chat")).worst == RunWalk.Run(actions: 4, depth: 0))
    }

    @Test func theLeastValueABoundPassesAtIsFoundForEveryValue() {
        for needed in 0...Limits.standard.children {
            #expect(LoweredBounds.least(\.children) { $0.children >= needed } == needed)
        }
    }

    @Test func theCheckerAcceptsAnExampleAtItsMeasuredValuesAndRefusesItOneBelow() throws {
        let measured = try LoweredBounds.measure("shop")
        let vocabulary = try ExampleRegistrations.vocabulary()
        for (name, bound) in LoweredBounds.bounds.sorted(by: { $0.key < $1.key }) {
            let value = try #require(measured[name])
            var limits = Limits.standard
            limits[keyPath: bound] = value
            let check = ProjectCheck(vocabulary: vocabulary, limits: limits, configuration: .debug)
            #expect(check.validate(projectAt: ExampleProjects.folder("shop"), checksLock: false).isValid, "\(name)")
            guard value > 0 else { continue }
            limits[keyPath: bound] = value - 1
            let below = ProjectCheck(vocabulary: vocabulary, limits: limits, configuration: .debug)
            #expect(!below.validate(projectAt: ExampleProjects.folder("shop"), checksLock: false).isValid, "\(name)")
        }
    }
}
