import NamusKitLanguage

/// The runs an app's action lists make, walked as the runner runs them, for the longest a run can be and how deeply
/// its named lists nest: the work `RendererLimits.actionsPerRun` and `runDepth` bound, which no checker counts.
///
/// A run starts with each list an event holds: a screen's own, a node's, an accessibility action's and an alert
/// option's, each a run of its own. It takes one action from its budget for each action it reaches, so the walk counts
/// every action, the longer of each one's `then` and `catch` with its `finally`, and the named list a `run` runs, one
/// level deeper. The walk takes the longer branch where the runner takes the one an outcome picks, so it finds the
/// worst of every way a run can go; the renderer's tests drive the example's longest run through the runner at the
/// walk's counts, and one below them, so the walk can't drift from how the runner counts.
package struct RunWalk {
    /// A run at its worst: the most actions it takes, and the most named lists it nests.
    package struct Run: Equatable, Sendable {
        /// The most actions the run takes from its budget.
        package var actions = 0
        /// The most named lists it runs inside one another.
        package var depth = 0

        /// A run of `actions` actions, nesting `depth` named lists.
        package init(actions: Int = 0, depth: Int = 0) {
            self.actions = actions
            self.depth = depth
        }
    }

    /// The app walked.
    package let app: ValidatedApp

    /// A walk of `app`'s action lists.
    package init(app: ValidatedApp) {
        self.app = app
    }

    /// The longest run and the deepest nesting any of the app's runs reaches; they may be two different runs.
    package var worst: Run {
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

    /// Every list a run starts with on `screen`: its own events', its alert options', and its nodes' events' and
    /// accessibility actions', in its body, its toolbar and its bottom bar.
    package static func entries(of screen: ScreenDefinition) -> [[Action]] {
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
    package static func run(_ list: [Action], on screen: ScreenDefinition, running: Set<Identifier> = []) -> Run {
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
}
