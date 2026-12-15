import Foundation
import NamusKitCore
import NamusKitLanguage
import Observation

/// One screen on a navigation stack: the screen, the arguments navigation gave it, and which of them are sensitive.
///
/// Each push makes a new instance, so pushing one screen twice keeps two sets of state.
package struct ScreenInstance: Hashable, Identifiable, Sendable {
    /// This instance, never another's.
    package let id: UUID
    /// The screen's identifier: one of the app's screens, or a native screen.
    let screen: Identifier
    /// The screen's parameters, each checked against its declared type.
    let arguments: [Identifier: Value]
    /// The parameters given a sensitive value.
    let sensitiveArguments: Set<Identifier>

    package init(screen: Identifier, arguments: [Identifier: Value] = [:], sensitiveArguments: Set<Identifier> = []) {
        id = UUID()
        self.screen = screen
        self.arguments = arguments
        self.sensitiveArguments = sensitiveArguments
    }
}

/// A screen presented over the others, with the stack pushed inside it.
struct Presentation: Hashable, Identifiable, Sendable {
    /// The screen presented.
    let root: ScreenInstance
    /// How it's presented.
    let style: Action.PresentationStyle
    /// The screens pushed inside it.
    var path: [ScreenInstance] = []

    var id: UUID { root.id }
}

/// Where the person is in the app: the stack, or the tabs and each tab's stack, and the screens presented over them.
///
/// Every change goes through one of its methods, each bounded by ``RendererLimits``, and each writes under
/// "renderer.navigation" at notice: the screens it moved between and how, by their identifiers from the bundle. A
/// move it can't make, such as a back with nowhere to go, changes nothing and is noted at debug.
@MainActor
@Observable
final class NavigationModel {
    /// The tabs, in order; empty for an app with one stack.
    let tabs: [AppManifest.Tab]
    /// The root screen of each tab, or of the stack under the identifier `stack`.
    let roots: [Identifier: ScreenInstance]
    /// The tab shown; nil for an app with one stack.
    var selectedTab: Identifier?
    /// The screens pushed on each tab's stack, or on the stack's under `stack`.
    var paths: [Identifier: [ScreenInstance]]
    /// The screens presented, innermost last.
    var presented: [Presentation] = []

    @ObservationIgnored private let limits: RendererLimits
    @ObservationIgnored private let log: Log

    /// The identifier the one stack of a stack app is kept under.
    static let stackID: Identifier = "stack"

    /// Navigation in the structure `navigation` declares.
    init(_ navigation: AppManifest.Navigation, limits: RendererLimits, log: Log) {
        var log = log
        log.category = "renderer.navigation"
        self.limits = limits
        self.log = log
        switch navigation {
        case .stack(let root):
            tabs = []
            roots = [Self.stackID: ScreenInstance(screen: root)]
            paths = [Self.stackID: []]
            selectedTab = nil
        case .tabs(let tabs):
            self.tabs = tabs
            roots = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, ScreenInstance(screen: $0.root)) })
            paths = Dictionary(uniqueKeysWithValues: tabs.map { ($0.id, []) })
            selectedTab = tabs.first?.id
        }
    }

    /// The stack the person sees: the innermost presentation's, or the selected tab's, or the one stack.
    private var currentStackID: Identifier {
        selectedTab ?? Self.stackID
    }

    /// The screen on top: the one the person sees.
    var top: ScreenInstance? {
        if let presentation = presented.last { return presentation.path.last ?? presentation.root }
        return paths[currentStackID]?.last ?? roots[currentStackID]
    }

    /// Every screen instance on any stack or presentation, so their state can be kept and the rest let go.
    var liveInstances: Set<UUID> {
        var ids = Set(roots.values.map(\.id))
        for path in paths.values { ids.formUnion(path.map(\.id)) }
        for presentation in presented {
            ids.insert(presentation.root.id)
            ids.formUnion(presentation.path.map(\.id))
        }
        return ids
    }

    /// Pushes `instance` on the stack the person sees. Returns false, changing nothing, past the stack's bound.
    @discardableResult
    func push(_ instance: ScreenInstance) -> Bool {
        let from = top?.screen
        if presented.isEmpty {
            let id = currentStackID
            guard (paths[id]?.count ?? 0) < limits.stackDepth else { return refuse("push", to: instance.screen) }
            paths[id, default: []].append(instance)
        } else {
            guard presented[presented.count - 1].path.count < limits.stackDepth else {
                return refuse("push", to: instance.screen)
            }
            presented[presented.count - 1].path.append(instance)
        }
        log.notice("Navigated from \(public: from?.rawValue ?? "-") to \(public: instance.screen) by push")
        return true
    }

    /// Presents `instance` over the screens. Returns false, changing nothing, past the presentations' bound.
    @discardableResult
    func present(_ instance: ScreenInstance, style: Action.PresentationStyle) -> Bool {
        guard presented.count < limits.presentationDepth else { return refuse("present", to: instance.screen) }
        let from = top?.screen
        presented.append(Presentation(root: instance, style: style))
        log.notice(
            "Navigated from \(public: from?.rawValue ?? "-") to \(public: instance.screen) by \(public: style.rawValue)"
        )
        return true
    }

    /// Pops the top screen of the stack the person sees. Returns false when it holds only its root.
    @discardableResult
    func back() -> Bool {
        let from = top?.screen
        if !presented.isEmpty {
            guard !presented[presented.count - 1].path.isEmpty else { return unchanged("back") }
            presented[presented.count - 1].path.removeLast()
        } else {
            let id = currentStackID
            guard paths[id]?.isEmpty == false else { return unchanged("back") }
            paths[id]?.removeLast()
        }
        log.notice("Navigated from \(public: from?.rawValue ?? "-") to \(public: top?.screen.rawValue ?? "-") by back")
        return true
    }

    /// Dismisses the innermost presentation. Returns false when nothing is presented.
    @discardableResult
    func dismiss() -> Bool {
        guard let presentation = presented.popLast() else { return unchanged("dismiss") }
        log.notice(
            "Navigated from \(public: presentation.root.screen) to \(public: top?.screen.rawValue ?? "-") by dismiss"
        )
        return true
    }

    /// Shows the tab `id`, dismissing what's presented. Returns false for an app without that tab.
    @discardableResult
    func select(tab id: Identifier) -> Bool {
        guard tabs.contains(where: { $0.id == id }) else { return unchanged("tab") }
        let from = top?.screen
        presented.removeAll()
        selectedTab = id
        log.notice("Navigated from \(public: from?.rawValue ?? "-") to \(public: top?.screen.rawValue ?? "-") by tab")
        return true
    }

    // MARK: The system's own moves

    /// Follows the system when it shortens a stack itself, as when the person swipes back or holds the back button.
    /// A path that isn't the stack's own shortened is ignored: only the renderer pushes.
    ///
    /// - Parameter presentation: The presentation whose stack it is; nil for a tab's or the app's stack.
    @discardableResult
    func follow(_ path: [ScreenInstance], in stack: Identifier?, presentation: Int? = nil) -> Bool {
        let current: [ScreenInstance]
        if let presentation {
            guard presented.indices.contains(presentation) else { return unchanged("back") }
            current = presented[presentation].path
        } else {
            current = paths[stack ?? Self.stackID] ?? []
        }
        guard path.count < current.count, Array(current.prefix(path.count)) == path else { return unchanged("back") }
        let from = current.last?.screen
        if let presentation {
            presented[presentation].path = path
        } else {
            paths[stack ?? Self.stackID] = path
        }
        log.notice("Navigated from \(public: from?.rawValue ?? "-") to \(public: top?.screen.rawValue ?? "-") by back")
        return true
    }

    /// Follows the system when it dismisses the presentation at `level` itself, as when the person swipes a sheet
    /// down: it and every presentation over it go.
    @discardableResult
    func followDismissal(of level: Int) -> Bool {
        guard presented.indices.contains(level) else { return unchanged("dismiss") }
        let from = presented[level].root.screen
        presented.removeSubrange(level...)
        log.notice("Navigated from \(public: from) to \(public: top?.screen.rawValue ?? "-") by dismiss")
        return true
    }

    private func refuse(_ move: String, to screen: Identifier) -> Bool {
        log.warning("Refused a \(public: move) to \(public: screen): navigation is as deep as it may go")
        return false
    }

    private func unchanged(_ move: String) -> Bool {
        log.debug("Nothing to do for \(public: move)")
        return false
    }
}
