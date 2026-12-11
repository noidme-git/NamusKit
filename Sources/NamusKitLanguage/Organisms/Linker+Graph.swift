import Foundation

extension Linker {
    // MARK: Named action lists

    /// Finds, for each screen, the named lists run from an event that isn't a person's own, directly or through
    /// other lists, and reports lists that run each other in a loop with no person's action between.
    mutating func collectRuns() {
        for id in project.screens.keys.sorted() {
            guard let located = project.screens[id] else { continue }
            let screen = located.value
            var edges: [Identifier: Set<Identifier>] = [:]
            var nonUserRoots: Set<Identifier> = []
            func visit(_ actions: [Action], isUserAction: Bool, from list: Identifier?) {
                for action in actions {
                    if case .run(let target) = action.effect {
                        if let list {
                            edges[list, default: []].insert(target)
                        } else if !isUserAction {
                            nonUserRoots.insert(target)
                        }
                    }
                    for nested in [action.onSuccess, action.onFailure, action.onCompletion] {
                        visit(nested, isUserAction: isUserAction, from: list)
                    }
                }
            }
            func visit(_ node: Node) {
                let schema = vocabulary.components[node.type]
                for (event, actions) in node.events {
                    let isUserAction = schema?.events.first { $0.name == event }?.isUserAction ?? false
                    visit(actions, isUserAction: isUserAction, from: nil)
                }
                for action in node.accessibility.actions { visit(action.actions, isUserAction: true, from: nil) }
                for contained in node.containedNodes { visit(contained) }
            }
            for (event, actions) in screen.events { visit(actions, isUserAction: event.isUserAction, from: nil) }
            for alert in screen.alerts.values {
                for button in alert.buttons { visit(button.actions, isUserAction: true, from: nil) }
            }
            for (name, actions) in screen.actionLists { visit(actions, isUserAction: true, from: name) }
            for item in screen.toolbar { visit(item.item) }
            visit(screen.body)
            if let bottomBar = screen.bottomBar { visit(bottomBar) }

            var nonUser = nonUserRoots
            var frontier = Array(nonUserRoots)
            while let list = frontier.popLast() {
                for next in edges[list] ?? [] where nonUser.insert(next).inserted { frontier.append(next) }
            }
            nonUserLists[id] = nonUser

            for list in Self.cycle(in: edges) {
                report(
                    .runCycle,
                    file: located.path,
                    at: JSONPointer.root.appending("actions").appending(list.rawValue),
                    """
                    Named lists run each other in a loop with no person's action between. Break the loop, or put a \
                    button between, as an alert's Retry is.
                    """
                )
            }
        }
    }

    /// The nodes on a cycle of `edges`, each once, sorted.
    static func cycle(in edges: [Identifier: Set<Identifier>]) -> [Identifier] {
        var onCycle: Set<Identifier> = []
        for start in edges.keys {
            var stack: [Identifier] = Array(edges[start] ?? [])
            var seen: Set<Identifier> = []
            while let node = stack.popLast() {
                if node == start {
                    onCycle.insert(start)
                    break
                }
                guard seen.insert(node).inserted else { continue }
                stack += edges[node] ?? []
            }
        }
        return onCycle.sorted()
    }

    // MARK: Fragments

    /// The fragments a node inserts directly, as many times as it does.
    static func insertedFragments(in node: Node) -> [Identifier] {
        var found: [Identifier] = []
        if node.type == .fragment, case .literal(.string(let name))? = node.properties["fragment"],
           let id = Identifier(rawValue: name) {
            found.append(id)
        }
        for contained in node.containedNodes { found += insertedFragments(in: contained) }
        return found
    }

    /// Reports fragments that insert themselves, and screens whose fragments nest past the limit.
    mutating func checkFragmentGraph() {
        var edges: [Identifier: Set<Identifier>] = [:]
        for (id, fragment) in project.fragments {
            edges[id] = Set(Self.insertedFragments(in: fragment.value.body))
        }
        cyclicFragments = Set(Self.cycle(in: edges))
        for id in cyclicFragments.sorted() {
            report(
                .fragmentCycle,
                file: project.fragments[id]?.path ?? "",
                at: .root,
                "The fragment inserts itself, directly or through other fragments."
            )
        }
        var depths: [Identifier: Int] = [:]
        func depth(_ id: Identifier) -> Int {
            if let known = depths[id] { return known }
            guard !cyclicFragments.contains(id) else { return 0 }
            depths[id] = 1
            let result = 1 + (edges[id] ?? []).map(depth).max().orZero
            depths[id] = result
            return result
        }
        for id in project.screens.keys.sorted() {
            guard let located = project.screens[id] else { continue }
            let screen = located.value
            let nodes = [screen.body] + screen.toolbar.map(\.item) + (screen.bottomBar.map { [$0] } ?? [])
            let deepest = nodes.flatMap(Self.insertedFragments).map(depth).max().orZero
            if deepest > limits.fragmentDepth {
                report(
                    .fragmentTooDeep,
                    file: located.path,
                    at: .root,
                    "Fragments nest at most \(limits.fragmentDepth) deep; here they nest \(deepest)."
                )
            }
        }
    }

    // MARK: Navigation and counts

    /// The screens a screen navigates to, through its own actions and the fragments it inserts.
    private func reachedScreens(from owner: Owner) -> Set<Identifier> {
        var reached = targets[owner] ?? []
        var seen: Set<Identifier> = []
        var frontier = Array((inserts[owner] ?? [:]).keys)
        while let fragment = frontier.popLast() {
            guard seen.insert(fragment).inserted else { continue }
            reached.formUnion(targets[.fragment(fragment)] ?? [])
            frontier += (inserts[.fragment(fragment)] ?? [:]).keys
        }
        return reached
    }

    mutating func checkReachability() {
        var roots: [Identifier]
        switch manifest.value.navigation {
        case .stack(let root): roots = [root]
        case .tabs(let tabs): roots = tabs.map(\.root)
        }
        roots += manifest.value.deepLinks.map(\.screen)
        var reached: Set<Identifier> = []
        var frontier = roots
        while let screen = frontier.popLast() {
            guard reached.insert(screen).inserted else { continue }
            frontier += reachedScreens(from: .screen(screen))
        }
        let severity: Diagnostic.Severity = configuration == .release ? .error : .warning
        for id in project.screens.keys.sorted() where !reached.contains(id) {
            report(
                .unreachableScreen,
                severity,
                file: project.screens[id]?.path ?? "",
                at: .root,
                """
                No navigation, tab or deep link reaches this screen, so no one, App Review included, can see it. \
                Navigate to it, or remove it.
                """
            )
        }
    }

    mutating func countNodes() {
        var totals: [Identifier: Int] = [:]
        func total(ofFragment id: Identifier) -> Int {
            if let known = totals[id] { return known }
            guard !cyclicFragments.contains(id) else { return 0 }
            totals[id] = 0
            let inserted = (inserts[.fragment(id)] ?? [:]).reduce(0) { $0 + $1.value * total(ofFragment: $1.key) }
            let result = (ownNodes[.fragment(id)] ?? 0) + inserted
            totals[id] = result
            return result
        }
        var appTotal = 0
        for id in project.screens.keys.sorted() {
            let owner = Owner.screen(id)
            let inserted = (inserts[owner] ?? [:]).reduce(0) { $0 + $1.value * total(ofFragment: $1.key) }
            let screenTotal = (ownNodes[owner] ?? 0) + inserted
            appTotal += screenTotal
            if screenTotal > limits.nodesPerScreen {
                report(
                    .tooManyNodes,
                    file: project.screens[id]?.path ?? "",
                    at: .root,
                    """
                    A screen has at most \(limits.nodesPerScreen) nodes with its fragments inserted; this one has \
                    \(screenTotal). Use ForEach for long lists.
                    """
                )
            }
        }
        if appTotal > limits.nodesPerApp {
            report(
                .tooManyNodes,
                file: manifest.path,
                at: .root,
                "The app has at most \(limits.nodesPerApp) nodes; it has \(appTotal)."
            )
        }
        if project.screens.count > limits.screens {
            report(
                .tooManyNodes,
                file: manifest.path,
                at: .root,
                "The app has at most \(limits.screens) screens; it has \(project.screens.count)."
            )
        }
        totalNodes = appTotal
    }
}
