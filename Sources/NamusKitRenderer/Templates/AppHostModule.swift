import Foundation
import NamusKitApp
import NamusKitCore
import NamusKitLanguage

/// Loads a Namus app from the app's bundle as the app starts, as one of its NamusKitApp modules.
///
/// It adds the renderer's components and the configuration's adapters to the registry every module shares, so the
/// language checks definitions against exactly what this renderer draws together with what other kits register. When
/// it starts, it validates the project with the vocabulary all modules registered into, and the host draws it:
///
/// ```swift
/// let renderer = AppHostModule(configuration: RendererConfiguration(data: messages, keptState: settingsStore))
/// let model = AppModel(modules: [messagesModule, renderer])
/// // Links that lead inside the app go through the model's route table, once the model exists:
/// renderer.app.inAppLinks = RouteLinkOpener(model)
/// // In the scene:
/// AppRoot(model: model) { AppHost(renderer.app) }
/// ```
///
/// A project that doesn't validate doesn't stop the app: the host shows that it couldn't start, with Try Again. The
/// module also adds its ``HostedApp``'s data wipe step (``HostedApp/register(into:)``), which erases the app state its
/// runs keep, under a key made from the module's identifier and folder unless the configuration names one, so a wipe
/// erases it whether or not the project has loaded.
public struct AppHostModule: Module {
    /// The module's identifier.
    public let id: ModuleID
    /// The app it loads, for ``AppHost/init(_:)``.
    public let app: HostedApp

    private let bundle: Bundle
    private let folder: String
    private let adapters: ComponentAdapters
    /// Makes the loader once the vocabulary is known, with the build, the limits and the clock given.
    private let makeLoader: @Sendable (Vocabulary, Log) -> AppLoader

    /// A module loading the project in `folder` of `bundle`.
    ///
    /// - Parameters:
    ///   - id: The module's identifier.
    ///   - bundle: The bundle holding the project, usually `.main`.
    ///   - folder: The project's folder in the bundle.
    ///   - build: The build's configuration, for the checks that differ between debug and release builds.
    ///   - limits: The bounds every file of the project is held to.
    ///   - configuration: What the renderer needs from the app.
    ///   - clock: The clock loading is timed on.
    @MainActor
    public init(
        id: ModuleID = "renderer",
        bundle: Bundle = .main,
        folder: String = AppLoader.defaultFolder,
        build: BuildConfiguration = .release,
        limits: Limits = .standard,
        configuration: RendererConfiguration,
        clock: some Clock<Duration> = ContinuousClock()
    ) {
        self.id = id
        self.bundle = bundle
        self.folder = folder
        adapters = configuration.adapters
        makeLoader = { vocabulary, log in
            AppLoader(vocabulary: vocabulary, limits: limits, configuration: build, clock: clock, log: log)
        }
        app = HostedApp(
            configuration: configuration,
            defaultKeptStateKey: PersistedState.key(forModule: id.rawValue, folder: folder)
        )
    }

    /// Adds the renderer's components, the configuration's adapters and native screens, and the hosted app's step
    /// that wipes its kept state, named after the key it's kept under, so an app with several renderer modules has one
    /// step for each.
    public func register(into registry: inout Registry) {
        adapters.register(into: &registry)
        app.register(into: &registry)
    }

    /// Validates the project against everything the app's modules registered, and hands it to the host.
    public func start(with context: any ModuleContext) async throws {
        let loader = makeLoader(Vocabulary(registry: context.registry, log: context.log), context.log)
        let bundle = bundle
        let folder = folder
        await app.load(with: { () async throws(LanguageError) -> ValidatedApp in
            try await loader.load(from: bundle, folder: folder)
        })
    }
}
