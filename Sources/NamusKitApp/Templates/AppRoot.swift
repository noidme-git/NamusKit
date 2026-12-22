import NamusKitCore
import NamusKitUI
import SwiftUI

/// The root of each of an app's scenes: it installs the theme, the log and the app model, starts the model, shows
/// start-up progress and failures, and feeds the scene's activity and the links it opens to the model.
///
/// ```swift
/// WindowGroup {
///     AppRoot(model: model, theme: .glass) {
///         ShopTabs()
///     }
/// }
/// ```
///
/// While the app starts, the root shows a progress ring; once it runs, the content. It shows a failure screen instead
/// when the modules don't fit together, a mistake in code, or when a required module isn't running, with a button
/// that tries again. While a retry starts a required module again the ring shows; a retry of other modules leaves the
/// content as it is. Both screens are NamusKitUI's own parts (``RingProgressViewStyle``, `EmptyState` and the primary
/// button style) on the theme's background, in the kit's words.
///
/// Give the root the app's mark and the start-up screen shows it above the ring, in a square as wide as the ring, on
/// the theme's accent fill with the colour that reads on it, at the theme's large corners. The mark is decoration:
/// VoiceOver skips it and hears the ring and its words, which stay the kit's. Pass art that fits the room it's given,
/// such as a template image, resizable and scaled to fit, or a symbol; the failure screen and the content don't show
/// it.
///
/// ```swift
/// AppRoot(model: model, theme: .solid) {
///     ShopTabs()
/// } brand: {
///     Image("Mark").resizable().scaledToFit()
/// }
/// ```
///
/// Below it, views read the model with `@Environment(AppModel.self)`, the app's clock with `@Environment(\.stopwatch)`,
/// and NamusKitUI's views find the theme and the app model's log. Use one root per scene, all with the same model: the
/// model works out the app's activity from all of them.
///
/// The root writes to the log under "app.root": at notice which screen shows, at info when people try again.
public struct AppRoot<Content: View, Brand: View>: View {
    private let model: AppModel
    private let theme: Theme
    private let role: SceneRole
    private let content: Content
    private let brand: Brand?

    @Environment(\.scenePhase) private var scenePhase
    @State private var sceneID = UUID()

    /// Creates the root of a scene whose start-up screen shows the app's mark above the ring.
    ///
    /// - Parameters:
    ///   - model: The app's model, the same for every scene.
    ///   - theme: The theme the scene wears. NamusKitUI's glass theme by default.
    ///   - role: What the scene is for. The main window by default.
    ///   - content: What the scene shows once the app runs.
    ///   - brand: The app's mark, drawn on the theme's accent fill while the app starts; decoration, which VoiceOver
    ///     skips.
    public init(
        model: AppModel,
        theme: Theme = .glass,
        role: SceneRole = .main,
        @ViewBuilder content: () -> Content,
        @ViewBuilder brand: () -> Brand
    ) {
        self.init(model: model, theme: theme, role: role, content: content(), brand: brand())
    }

    private init(model: AppModel, theme: Theme, role: SceneRole, content: Content, brand: Brand?) {
        self.model = model
        self.theme = theme
        self.role = role
        self.content = content
        self.brand = brand
    }

    /// The scene: progress, a failure or the content, with the theme, log and model installed.
    public var body: some View {
        let screen = RootScreen(model)
        Group {
            switch screen {
            case .progress:
                StartupProgressScreen(progress: model.progress, brand: brand)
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
            model.setActivity(SceneActivity(phase), ofScene: sceneID, role: role)
        }
        .onChange(of: screen, initial: true) { _, screen in
            RootEvents(log: model.appLog).showing(screen)
        }
        .onDisappear {
            model.removeScene(sceneID)
        }
        .task {
            await model.start()
        }
        .theme(theme)
        .log(model.appLog)
    }

    private func retry() {
        RootEvents(log: model.appLog).retried()
        Task { await model.start() }
    }
}

extension AppRoot where Brand == EmptyView {
    /// Creates the root of a scene, its start-up screen the ring alone.
    ///
    /// - Parameters:
    ///   - model: The app's model, the same for every scene.
    ///   - theme: The theme the scene wears. NamusKitUI's glass theme by default.
    ///   - role: What the scene is for. The main window by default.
    ///   - content: What the scene shows once the app runs.
    public init(
        model: AppModel,
        theme: Theme = .glass,
        role: SceneRole = .main,
        @ViewBuilder content: () -> Content
    ) {
        self.init(model: model, theme: theme, role: role, content: content(), brand: nil)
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

    /// The screen for `model` as it is now.
    @MainActor
    init(_ model: AppModel) {
        self.init(
            phase: model.phase,
            hasBlockingFailures: !model.blockingFailures.isEmpty,
            isStartingRequiredModules: model.isStartingRequiredModules
        )
    }

    /// The screen for the app in `phase`, with or without a required module that isn't running, or that a retry is
    /// starting again.
    init(phase: LifecyclePhase, hasBlockingFailures: Bool, isStartingRequiredModules: Bool = false) {
        switch phase {
        case .idle, .starting:
            self = .progress
        case .misconfigured:
            self = .failure(canRetry: false)
        case .running, .stopping, .stopped:
            if hasBlockingFailures {
                self = .failure(canRetry: true)
            } else if phase == .running, isStartingRequiredModules {
                self = .progress
            } else {
                self = .content
            }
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

/// The progress ring the root shows while the app starts, under the app's mark where it gives one, on the theme's
/// background.
private struct StartupProgressScreen<Brand: View>: View {
    let progress: StartupProgress
    let brand: Brand?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xLarge) {
            if let brand {
                StartupBrand(mark: brand)
            }
            ProgressView(value: progress.fractionCompleted) {
                Text(RootStrings.starting)
            }
            .progressViewStyle(.ring)
            .controlSize(RootLook.ringSize)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .surface(.background, in: Rectangle())
    }
}

/// The app's mark on the start-up screen: in a square as wide as the ring under it, inset by the theme's spacing, on
/// the accent fill with the colour that reads on it, at the theme's large corners. Decoration, which VoiceOver skips.
private struct StartupBrand<Mark: View>: View {
    let mark: Mark

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let side = RootLook.brandSide(theme.sizes)
        mark
            .foregroundStyle(theme.palette.accent.onFill)
            .padding(theme.spacing.medium)
            .frame(width: side, height: side)
            .background(theme.palette.accent.fill, in: .rect(cornerRadius: theme.corners.large))
            .accessibilityHidden(true)
    }
}

/// The start-up screen's rules: the size of its ring, and of the app's mark above it.
enum RootLook {
    /// The control size the progress ring is drawn at.
    static let ringSize = ControlSize.large

    /// The side of the square the app's mark sits in, in `sizes`: the ring's diameter, so the two line up.
    static func brandSide(_ sizes: Theme.Sizes) -> CGFloat {
        sizes.ringDiameter(ringSize)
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
