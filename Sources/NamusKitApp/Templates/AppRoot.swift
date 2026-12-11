import NamusKitCore
import NamusKitUI
import SwiftUI

/// The root of each of an app's scenes: it installs the theme, the log and the app model, starts the model, shows
/// start-up progress and failures, and feeds the scene's activity and the links it opens to the model.
///
/// ```swift
/// WindowGroup {
///     AppRoot(model: model, theme: .glass, log: log) {
///         ShopTabs()
///     }
/// }
/// ```
///
/// While the app starts, the root shows a progress ring; once it runs, the content. It shows a failure screen instead
/// when the modules don't fit together, a mistake in code, or when a required module isn't running, with a button
/// that tries again. Both screens are NamusKitUI's own parts (``RingProgressViewStyle``, `EmptyState` and the primary
/// button style) on the theme's background, in the kit's words.
///
/// Below it, views read the model with `@Environment(AppModel.self)`, the app's clock with `@Environment(\.stopwatch)`,
/// and NamusKitUI's views find the theme and the log. Use one root per scene, all with the same model: the model works
/// out the app's activity from all of them.
///
/// The root writes to the log under "app.root": at notice which screen shows, at info when people try again.
public struct AppRoot<Content: View>: View {
    private let model: AppModel
    private let theme: Theme
    private let log: Log
    private let role: SceneRole
    private let content: Content

    @Environment(\.scenePhase) private var scenePhase
    @State private var sceneID = UUID()

    /// Creates the root of a scene.
    ///
    /// - Parameters:
    ///   - model: The app's model, the same for every scene.
    ///   - theme: The theme the scene wears. NamusKitUI's glass theme by default.
    ///   - log: The log the scene's views write to.
    ///   - role: What the scene is for. The main window by default.
    ///   - content: What the scene shows once the app runs.
    public init(
        model: AppModel,
        theme: Theme = .glass,
        log: Log = .disabled,
        role: SceneRole = .main,
        @ViewBuilder content: () -> Content
    ) {
        self.model = model
        self.theme = theme
        self.log = log
        self.role = role
        self.content = content()
    }

    /// The scene: progress, a failure or the content, with the theme, log and model installed.
    public var body: some View {
        let screen = RootScreen(phase: model.phase, hasBlockingFailures: !model.blockingFailures.isEmpty)
        Group {
            switch screen {
            case .progress:
                StartupProgressScreen(progress: model.progress)
            case .failure(let canRetry):
                StartupFailureScreen(canRetry: canRetry, retry: retry)
            case .content:
                content
            }
        }
        .environment(model)
        .environment(\.stopwatch, model.stopwatch)
        .onOpenURL { url in
            Task { await model.open(url) }
        }
        .onChange(of: scenePhase, initial: true) { _, phase in
            let activity = SceneActivity(phase)
            Task { await model.setActivity(activity, ofScene: sceneID, role: role) }
        }
        .onChange(of: screen, initial: true) { _, screen in
            RootEvents(log: log).showing(screen)
        }
        .onDisappear {
            Task { await model.removeScene(sceneID) }
        }
        .task {
            await model.start()
        }
        .theme(theme)
        .log(log)
    }

    private func retry() {
        RootEvents(log: log).retried()
        Task { await model.start() }
    }
}

/// Which screen the root shows.
enum RootScreen: Equatable {
    /// The progress ring, while the app starts.
    case progress
    /// The failure screen, with a button to try again when trying again could help.
    case failure(canRetry: Bool)
    /// The app's content.
    case content

    /// The screen for the app in `phase`, with or without a required module that isn't running.
    init(phase: LifecyclePhase, hasBlockingFailures: Bool) {
        switch phase {
        case .idle, .starting:
            self = .progress
        case .misconfigured:
            self = .failure(canRetry: false)
        case .running, .stopping, .stopped:
            self = hasBlockingFailures ? .failure(canRetry: true) : .content
        }
    }

    /// The screen's name, for the log.
    var name: String {
        switch self {
        case .progress: "progress"
        case .failure(canRetry: true): "failure"
        case .failure(canRetry: false): "misconfigured"
        case .content: "content"
        }
    }
}

/// What the root writes to the log, under "app.root".
struct RootEvents {
    /// The category its entries carry.
    static let category = "app.root"

    private let log: Log

    /// Events written to `log`, under the root's category.
    init(log: Log) {
        var log = log
        log.category = Self.category
        self.log = log
    }

    /// The root shows `screen`.
    func showing(_ screen: RootScreen) {
        log.notice("showing the \(public: screen.name) screen")
    }

    /// People asked to try starting again.
    func retried() {
        log.info("trying start-up again")
    }
}

/// The progress ring the root shows while the app starts, on the theme's background.
private struct StartupProgressScreen: View {
    let progress: StartupProgress

    var body: some View {
        ProgressView(value: progress.fractionCompleted) {
            Text(RootStrings.starting)
        }
        .progressViewStyle(.ring)
        .controlSize(.large)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(.background, in: Rectangle())
    }
}

/// The failure screen the root shows when the app can't be used, on the theme's background.
private struct StartupFailureScreen: View {
    let canRetry: Bool
    let retry: () -> Void

    var body: some View {
        EmptyState(
            RootStrings.failureTitle,
            systemImage: "exclamationmark.triangle",
            description: Text(canRetry ? RootStrings.failureMessage : RootStrings.misconfiguredMessage)
        ) {
            if canRetry {
                Button(RootStrings.tryAgain, action: retry)
                    .buttonStyle(.primary)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(.background, in: Rectangle())
    }
}

/// The root's words, from the kit's own String Catalog.
enum RootStrings {
    static let starting = LocalizedStringResource(
        "Starting…",
        bundle: #bundle,
        comment: "Under the progress ring while the app starts its parts."
    )
    static let failureTitle = LocalizedStringResource(
        "Couldn't Start",
        bundle: #bundle,
        comment: "Title of the screen shown when the app couldn't start a part it needs."
    )
    static let failureMessage = LocalizedStringResource(
        "Part of the app didn't start. Try again, or restart the app if this keeps happening.",
        bundle: #bundle,
        comment: "Under the title when a part the app needs didn't start, above a button that tries again."
    )
    static let misconfiguredMessage = LocalizedStringResource(
        "The app can't start. Update it, or contact its developer if this keeps happening.",
        bundle: #bundle,
        comment: "Under the title when the app is built wrongly and trying again won't help."
    )
    static let tryAgain = LocalizedStringResource(
        "Try Again",
        bundle: #bundle,
        comment: "Button that tries starting the app's parts again."
    )
}
