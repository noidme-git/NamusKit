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
                for button in alert.options { visit(button.actions, isUserAction: true, from: nil) }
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
        if let id = node.insertedFragment { found.append(id) }
        for contained in node.containedNodes { found += insertedFragments(in: contained) }
        return found
    }

    /// The fragments of `edges` that aren't on a cycle, each after every fragment it inserts, so a value computed
    /// over the graph in this order reads only values already computed. It's found with a list of fragments still
    /// to place, not on the thread's stack, so a chain as long as a project's files allow can't exhaust the stack.
    static func insertedFirst(
        _ edges: [Identifier: Set<Identifier>],
        leavingOut cyclic: Set<Identifier>
    ) -> [Identifier] {
        var order: [Identifier] = []
        var placed: Set<Identifier> = []
        for root in edges.keys.sorted() where !cyclic.contains(root) {
            var pending: [(id: Identifier, isExpanded: Bool)] = [(root, false)]
            while let (id, isExpanded) = pending.popLast() {
                guard !placed.contains(id) else { continue }
                if isExpanded {
                    placed.insert(id)
                    order.append(id)
                } else {
                    // Placed once what it inserts is: nothing it reaches leads back to it, since it's on no cycle.
                    pending.append((id, true))
                    for next in (edges[id] ?? []).sorted() where edges[next] != nil && !cyclic.contains(next) {
                        pending.append((next, false))
                    }
                }
            }
        }
        return order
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
        // A fragment on a cycle is reported as one and adds no depth; one that isn't there is one level.
        var depths: [Identifier: Int] = [:]
        func depth(_ id: Identifier) -> Int { depths[id] ?? (cyclicFragments.contains(id) ? 0 : 1) }
        for id in Self.insertedFirst(edges, leavingOut: cyclicFragments) {
            depths[id] = 1 + (edges[id] ?? []).map(depth).max().orZero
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

    /// Reports the screens no one can reach. A screen only a deep link reaches is warned about in every build: a
    /// person reaches it only with the link, App Review only when given one, and a renderer only when it routes
    /// links, so the release gate counts what navigation reaches, never a deep link alone.
    mutating func checkReachability() {
        let roots: [Identifier] = switch manifest.value.navigation {
        case .stack(let root): [root]
        case .tabs(let tabs): tabs.map(\.root)
        }
        let navigated = screensReached(from: roots)
        let linked = screensReached(from: roots + manifest.value.deepLinks.map(\.screen))
        let severity: Diagnostic.Severity = configuration == .release ? .error : .warning
        for id in project.screens.keys.sorted() where !navigated.contains(id) {
            let isLinked = linked.contains(id)
            report(
                .unreachableScreen,
                isLinked ? .warning : severity,
                file: project.screens[id]?.path ?? "",
                at: .root,
                isLinked
                    ? """
                    Only a deep link reaches this screen, so App Review sees it only when given the link. Navigate \
                    to it from a screen that's reached, too.
                    """
                    : """
                    No navigation, tab or deep link reaches this screen, so no one, App Review included, can see \
                    it. Navigate to it, or remove it.
                    """
            )
        }
    }

    /// Every screen reached from `roots`, through each screen's own navigation and the fragments it inserts.
    private func screensReached(from roots: [Identifier]) -> Set<Identifier> {
        var reached: Set<Identifier> = []
        var frontier = roots
        while let screen = frontier.popLast() {
            guard reached.insert(screen).inserted else { continue }
            frontier += reachedScreens(from: .screen(screen))
        }
        return reached
    }

    /// Counts every screen's nodes with its fragments inserted, and the app's, reporting those past the limits.
    ///
    /// Insertions multiply down a fragment chain, so a few fragments that each insert the next many times describe
    /// more nodes than an `Int` holds. Every count saturates at ``NodeCount/ceiling``, one past the larger limit:
    /// a project can only ever be too large, never crash the count.
    mutating func countNodes() {
        let largest = max(limits.nodesPerScreen, limits.nodesPerApp)
        let counts = NodeCount(ceiling: largest == .max ? .max : largest + 1)
        // Each fragment's total, after the totals of the fragments it inserts; one on a cycle counts none.
        var totals: [Identifier: Int] = [:]
        func total(ofFragment id: Identifier) -> Int { totals[id] ?? 0 }
        let insertions = Dictionary(uniqueKeysWithValues: project.fragments.keys.map { id in
            (id, Set((inserts[.fragment(id)] ?? [:]).keys))
        })
        for id in Self.insertedFirst(insertions, leavingOut: cyclicFragments) {
            totals[id] = counts.total(own: ownNodes[.fragment(id)] ?? 0, inserting: inserts[.fragment(id)] ?? [:]) {
                total(ofFragment: $0)
            }
        }
        var appTotal = 0
        for id in project.screens.keys.sorted() {
            let owner = Owner.screen(id)
            let screenTotal = counts.total(own: ownNodes[owner] ?? 0, inserting: inserts[owner] ?? [:]) {
                total(ofFragment: $0)
            }
            appTotal = counts.sum(appTotal, screenTotal)
            if screenTotal > limits.nodesPerScreen {
                report(
                    .tooManyNodes,
                    file: project.screens[id]?.path ?? "",
                    at: .root,
                    """
                    A screen has at most \(limits.nodesPerScreen) nodes with its fragments inserted; this one has \
                    \(counts.describe(screenTotal)). Use ForEach for long lists.
                    """
                )
            }
        }
        if appTotal > limits.nodesPerApp {
            report(
                .tooManyNodes,
                file: manifest.path,
                at: .root,
                "The app has at most \(limits.nodesPerApp) nodes; it has \(counts.describe(appTotal))."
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

/// Node counts that saturate at a ceiling instead of overflowing, for fragments inserted into fragments.
struct NodeCount {
    /// The count every total stops at: one past the larger node limit, so a saturated count is always too many.
    let ceiling: Int

    /// The nodes of an owner: its own, and each fragment it inserts times how often it inserts it.
    func total(own: Int, inserting inserts: [Identifier: Int], fragmentTotal: (Identifier) -> Int) -> Int {
        var result = min(own, ceiling)
        for (fragment, times) in inserts.sorted(by: { $0.key.rawValue < $1.key.rawValue }) {
            guard result < ceiling else { break }
            result = sum(result, product(times, fragmentTotal(fragment)))
        }
        return result
    }

    /// `lhs + rhs`, at most the ceiling.
    func sum(_ lhs: Int, _ rhs: Int) -> Int {
        let (result, overflow) = lhs.addingReportingOverflow(rhs)
        return overflow ? ceiling : min(result, ceiling)
    }

    /// `lhs * rhs`, at most the ceiling.
    func product(_ lhs: Int, _ rhs: Int) -> Int {
        let (result, overflow) = lhs.multipliedReportingOverflow(by: rhs)
        return overflow ? ceiling : min(result, ceiling)
    }

    /// A count for a message: the number, or "more than" the largest limit once it has saturated.
    func describe(_ count: Int) -> String {
        count >= ceiling ? "more than \(ceiling - 1)" : "\(count)"
    }
}
