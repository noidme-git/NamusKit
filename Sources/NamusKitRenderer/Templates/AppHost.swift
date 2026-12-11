import NamusKitCore
import NamusKitLanguage
import NamusKitUI
import SwiftUI

/// Runs a validated app: its navigation, screens, state, actions and theme, drawn with NamusKitUI.
///
/// Give it the app a `AppLoader` validated, and what the renderer needs from the app around it:
///
/// ```swift
/// AppHost(app: app, configuration: RendererConfiguration(
///     adapters: adapters,
///     capabilities: CapabilityPolicy(allowing: ["message.send"]),
///     data: messages,
///     inAppLinks: RouteLinkOpener(appModel),
///     keptState: settingsStore
/// ))
/// ```
///
/// Or let an ``AppHostModule`` load the app as the app starts, and draw it with ``init(_:)``.
///
/// The host follows SwiftUI's environment into what formulas read under `env` (locale, layout direction, colour
/// scheme, Dynamic Type), wears the app's theme, and hands links that leave the app to SwiftUI's `openURL` once the
/// person confirms them.
public struct AppHost: View {
    private enum Source {
        case app(ValidatedApp, RendererConfiguration)
        case hosted(HostedApp)
    }

    private let source: Source

    /// A host running `app`, configured by `configuration`.
    public init(app: ValidatedApp, configuration: RendererConfiguration) {
        source = .app(app, configuration)
    }

    /// A host running the app `hosted` loads: a progress view while it loads, the renderer's own words with Try Again
    /// when it couldn't.
    public init(_ hosted: HostedApp) {
        source = .hosted(hosted)
    }

    public var body: some View {
        switch source {
        case .app(let app, let configuration):
            RuntimeHost { AppRuntime(app: app, configuration: configuration) }
        case .hosted(let hosted):
            HostedAppView(hosted: hosted)
        }
    }
}

/// Draws what a hosted app's loading reached.
private struct HostedAppView: View {
    let hosted: HostedApp

    var body: some View {
        switch hosted.phase {
        case .loading:
            ProgressView()
        case .ready(let app, let attempt):
            RuntimeHost { hosted.runtime(for: app) }.id(attempt)
        case .failed:
            EmptyState(Text(RendererStrings.couldNotStart), systemImage: "exclamationmark.triangle") {
                Button(RendererStrings.tryAgain) { hosted.retry() }
                    .buttonStyle(.secondary)
            }
        }
    }
}

/// Makes the app's runtime once, when the host first appears, and draws it.
private struct RuntimeHost: View {
    /// Makes the run: directly for an app given to the host, through its ``HostedApp`` for one a module loads, so a
    /// data wipe reaches its state.
    let makeRuntime: @MainActor () -> AppRuntime

    @State private var runtime: AppRuntime?

    var body: some View {
        if let runtime {
            RuntimeView(runtime: runtime)
        } else {
            Color.clear.onAppear { runtime = makeRuntime() }
        }
    }
}

/// The running app: its navigation, its presentations, its theme, and the environment formulas read.
private struct RuntimeView: View {
    let runtime: AppRuntime

    @Environment(\.openURL) private var openURL
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @Environment(\.colorScheme) private var colorScheme
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.horizontalSizeClass) private var horizontalSizeClass

    var body: some View {
        Group {
            switch runtime.app.manifest.navigation {
            case .stack:
                StackView(
                    runtime: runtime,
                    stack: NavigationModel.stackID,
                    root: runtime.navigation.roots[NavigationModel.stackID]
                )
            case .tabs(let tabs):
                TabsView(runtime: runtime, tabs: tabs)
            }
        }
        .modifier(PresentationLayer(runtime: runtime, level: 0))
        .theme(runtime.theme)
        .log(runtime.configuration.log)
        .onChange(of: snapshot, initial: true) { _, snapshot in apply(snapshot) }
        .onAppear {
            let openURL = openURL
            runtime.openOutside = { url in
                await withCheckedContinuation { continuation in
                    openURL(url) { continuation.resume(returning: $0) }
                }
            }
            runtime.start()
        }
        .onDisappear { runtime.stop() }
    }

    /// What formulas read of SwiftUI's environment.
    private var snapshot: EnvironmentSnapshot {
        EnvironmentSnapshot(
            locale: locale.identifier,
            layoutDirection: layoutDirection == .rightToLeft ? "rightToLeft" : "leftToRight",
            colorScheme: colorScheme == .dark ? "dark" : "light",
            dynamicTypeSize: "\(dynamicTypeSize)",
            isAccessibilitySize: dynamicTypeSize.isAccessibilitySize,
            reduceMotion: reduceMotion,
            horizontalSizeClass: horizontalSizeClass == .regular ? "regular" : "compact"
        )
    }

    /// Copies `snapshot` into the runtime's environment, member by member, so a formula draws again only when what it
    /// reads changed.
    private func apply(_ snapshot: EnvironmentSnapshot) {
        let environment = runtime.environment
        if environment.locale != snapshot.locale { environment.locale = snapshot.locale }
        if environment.layoutDirection != snapshot.layoutDirection {
            environment.layoutDirection = snapshot.layoutDirection
        }
        if environment.colorScheme != snapshot.colorScheme { environment.colorScheme = snapshot.colorScheme }
        if environment.dynamicTypeSize != snapshot.dynamicTypeSize {
            environment.dynamicTypeSize = snapshot.dynamicTypeSize
        }
        if environment.isAccessibilitySize != snapshot.isAccessibilitySize {
            environment.isAccessibilitySize = snapshot.isAccessibilitySize
        }
        if environment.reduceMotion != snapshot.reduceMotion { environment.reduceMotion = snapshot.reduceMotion }
        if environment.horizontalSizeClass != snapshot.horizontalSizeClass {
            environment.horizontalSizeClass = snapshot.horizontalSizeClass
        }
    }
}

/// What formulas read of SwiftUI's environment, as the language names it.
private struct EnvironmentSnapshot: Equatable {
    let locale: String
    let layoutDirection: String
    let colorScheme: String
    let dynamicTypeSize: String
    let isAccessibilitySize: Bool
    let reduceMotion: Bool
    let horizontalSizeClass: String
}

/// One navigation stack: a tab's, the app's, or a presentation's.
///
/// It's given its root rather than looking it up, so a presentation's stack still drawn while it's dismissed, after
/// navigation let it go, draws the root it had instead of reading past the end of the presentations.
private struct StackView: View {
    let runtime: AppRuntime
    let stack: Identifier
    let root: ScreenInstance?
    var presentation: Int?

    var body: some View {
        NavigationStack(path: path) {
            if let root {
                ScreenHost(instance: root, runtime: runtime)
                    .navigationDestination(for: ScreenInstance.self) { instance in
                        ScreenHost(instance: instance, runtime: runtime)
                    }
            }
        }
    }

    /// The stack's path; a shorter one written by the system, as a swipe back writes, is followed.
    private var path: Binding<[ScreenInstance]> {
        let runtime = runtime
        let stack = stack
        let presentation = presentation
        return Binding(
            get: {
                if let presentation {
                    return runtime.navigation.presented.indices.contains(presentation)
                        ? runtime.navigation.presented[presentation].path : []
                }
                return runtime.navigation.paths[stack] ?? []
            },
            set: { path in
                if runtime.navigation.follow(path, in: stack, presentation: presentation) { runtime.releaseSessions() }
            }
        )
    }
}

/// The app's tabs, each with its own stack, its words, its symbol and its badge.
private struct TabsView: View {
    let runtime: AppRuntime
    let tabs: [AppManifest.Tab]

    var body: some View {
        let context = ScreenContext(runtime: runtime, session: nil)
        TabView(selection: selection) {
            ForEach(tabs, id: \.id) { tab in
                Tab(
                    context.words(tab.title, locals: LocalScope()) ?? "",
                    systemImage: tab.systemImage,
                    value: tab.id,
                    role: tab.isSearch ? .search : nil
                ) {
                    StackView(runtime: runtime, stack: tab.id, root: runtime.navigation.roots[tab.id])
                }
                .badge(badge(of: tab, in: context))
            }
        }
    }

    private var selection: Binding<Identifier> {
        let runtime = runtime
        return Binding(
            get: { runtime.navigation.selectedTab ?? runtime.navigation.tabs.first?.id ?? NavigationModel.stackID },
            set: { id in
                if runtime.navigation.select(tab: id) { runtime.releaseSessions() }
            }
        )
    }

    /// The tab's badge count: zero, which shows none, when its formula has no value.
    private func badge(of tab: AppManifest.Tab, in context: ScreenContext) -> Int {
        guard let formula = tab.badge,
              case .integer(let count)? = context.evaluate(formula, locals: LocalScope()) else { return 0 }
        return max(count, 0)
    }
}

/// The presentation at `level` over what it modifies, as a sheet or over the full screen, and the ones over it.
private struct PresentationLayer: ViewModifier {
    let runtime: AppRuntime
    let level: Int

    func body(content: Content) -> some View {
        content
            .sheet(item: item(Self.sheetStyles)) { presentation in
                PresentedStack(runtime: runtime, level: level, presentation: presentation)
            }
            #if os(iOS)
            .fullScreenCover(item: item([.fullScreen])) { presentation in
                PresentedStack(runtime: runtime, level: level, presentation: presentation)
            }
            #endif
    }

    /// The styles drawn as a sheet: a cover over the full screen is one too where the system has no such cover.
    #if os(iOS)
    private static let sheetStyles: Set<Action.PresentationStyle> = [.sheet]
    #else
    private static let sheetStyles: Set<Action.PresentationStyle> = [.sheet, .fullScreen]
    #endif

    /// The presentation at this level in one of `styles`; the system's dismissing it is followed.
    private func item(_ styles: Set<Action.PresentationStyle>) -> Binding<Presentation?> {
        let runtime = runtime
        let level = level
        return Binding(
            get: {
                let presented = runtime.navigation.presented
                guard presented.indices.contains(level), styles.contains(presented[level].style) else { return nil }
                return presented[level]
            },
            set: { presentation in
                guard presentation == nil, runtime.navigation.followDismissal(of: level) else { return }
                runtime.releaseSessions()
            }
        )
    }
}

/// A presented screen's own stack, with the presentations over it.
private struct PresentedStack: View {
    let runtime: AppRuntime
    let level: Int
    let presentation: Presentation

    var body: some View {
        StackView(runtime: runtime, stack: presentation.root.screen, root: presentation.root, presentation: level)
            .modifier(PresentationLayer(runtime: runtime, level: level + 1))
    }
}
