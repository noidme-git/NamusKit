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
        // longer of `then` (two writes) and `catch` (an alert), and `finally` (a write). ExampleAppTests drives this
        // run through the runner at these counts and one below them.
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

/// The walk's own check: the actions it reaches, counted against the actions the definition files write.
extension RunWalk {
    /// Every action the app's screens hold, once each: in every list a run starts with, every named list, and the
    /// `then`, `catch` and `finally` in them.
    var actionCount: Int {
        app.screens.values.reduce(0) { total, screen in
            total + (Self.entries(of: screen) + Array(screen.actionLists.values)).reduce(0) { $0 + Self.count($1) }
        }
    }

    /// The actions `list` holds, its `then`, `catch` and `finally` included.
    static func count(_ list: [Action]) -> Int {
        list.reduce(0) { $0 + 1 + count($1.onSuccess) + count($1.onFailure) + count($1.onCompletion) }
    }

    /// The actions definition files write, read from the JSON itself rather than the model the walk reads: every `do`
    /// that names an effect. An alert option's `do` holds a list, not a name, and isn't one.
    static func writtenActions(in contents: [String: Data]) throws -> Int {
        var count = 0
        func visit(_ value: Any) {
            if let object = value as? [String: Any] {
                if object["do"] is String { count += 1 }
                object.values.forEach(visit)
            } else if let array = value as? [Any] {
                array.forEach(visit)
            }
        }
        for (path, data) in contents where path.hasSuffix(".namus.json") {
            visit(try JSONSerialization.jsonObject(with: data))
        }
        return count
    }
}
