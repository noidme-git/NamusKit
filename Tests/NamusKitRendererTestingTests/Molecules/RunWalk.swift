import Foundation
import NamusKitLanguage

/// The runs an app's action lists make, walked as the runner runs them, for the longest a run can be and how deeply
/// its named lists nest: the work `RendererLimits.actionsPerRun` and `runDepth` bound, which no checker counts.
///
/// A run starts with each list an event holds: a screen's own, a node's, an accessibility action's and an alert
/// option's, each a run of its own. It takes one action from its budget for each action it reaches, so the walk counts
/// every action, the longer of each one's `then` and `catch` with its `finally`, and the named list a `run` runs, one
/// level deeper.
struct RunWalk {
    /// A run at its worst: the most actions it takes, and the most named lists it nests.
    struct Run: Equatable {
        var actions = 0
        var depth = 0
    }

    /// The app walked.
    let app: ValidatedApp

    /// The longest run and the deepest nesting any of the app's runs reaches; they may be two different runs.
    var worst: Run {
        var worst = Run()
        for screen in app.screens.values {
            for list in Self.entries(of: screen) {
                let run = Self.run(list, on: screen)
                worst.actions = max(worst.actions, run.actions)
                worst.depth = max(worst.depth, run.depth)
            }
        }
        return worst
    }

    /// Every action the app's screens hold, once each: in every list a run starts with, every named list, and the
    /// `then`, `catch` and `finally` in them.
    var actionCount: Int {
        app.screens.values.reduce(0) { total, screen in
            total + (Self.entries(of: screen) + Array(screen.actionLists.values)).reduce(0) { $0 + Self.count($1) }
        }
    }

    /// Every list a run starts with on `screen`: its own events', its alert options', and its nodes' events' and
    /// accessibility actions', in its body, its toolbar and its bottom bar.
    static func entries(of screen: ScreenDefinition) -> [[Action]] {
        var lists = Array(screen.events.values) + screen.alerts.values.flatMap { $0.options.map(\.actions) }
        var nodes = [screen.body] + screen.toolbar.map(\.item) + (screen.bottomBar.map { [$0] } ?? [])
        while let node = nodes.popLast() {
            lists += node.events.values
            lists += node.accessibility.actions.map(\.actions)
            nodes += node.children + node.slots.values + (node.fallback.map { [$0] } ?? [])
        }
        return lists
    }

    /// The run `list` makes on `screen` at its worst. `running` holds the named lists it runs in, so a cycle, which the
    /// validator refuses, can't loop the walk.
    static func run(_ list: [Action], on screen: ScreenDefinition, running: Set<Identifier> = []) -> Run {
        var run = Run()
        for action in list {
            run.actions += 1
            if case .run(let name) = action.effect, !running.contains(name), let named = screen.actionLists[name] {
                let inner = Self.run(named, on: screen, running: running.union([name]))
                run.actions += inner.actions
                run.depth = max(run.depth, 1 + inner.depth)
            }
            let then = Self.run(action.onSuccess, on: screen, running: running)
            let caught = Self.run(action.onFailure, on: screen, running: running)
            let last = Self.run(action.onCompletion, on: screen, running: running)
            run.actions += max(then.actions, caught.actions) + last.actions
            run.depth = max(run.depth, then.depth, caught.depth, last.depth)
        }
        return run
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
