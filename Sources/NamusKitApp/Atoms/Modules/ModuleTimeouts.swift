/// How long a module may take to start, to stop, and to take in a change of the app's activity, measured on the app
/// model's clock.
///
/// A start that runs over is cancelled and the module marked failed; a stop or an activity change that runs over is
/// cancelled and logged, and the app moves on. An activity change goes to every running module at once, and
/// ``sceneChange`` bounds the whole delivery, however many modules there are: the system gives an app only a few
/// seconds when it goes to the background, so keep it short.
public struct ModuleTimeouts: Sendable, Equatable {
    /// How long a module may take to start, unless ``startOverrides`` names it.
    public var start: Duration
    /// How long a module may take to stop.
    public var stop: Duration
    /// How long the running modules together may take over ``Module/sceneActivityChanged(to:)`` for one change.
    public var sceneChange: Duration
    /// Start limits for modules that need another, such as one that opens a large store.
    public var startOverrides: [ModuleID: Duration]

    /// Creates time limits.
    ///
    /// - Parameters:
    ///   - start: How long a module may take to start. 10 seconds by default.
    ///   - stop: How long a module may take to stop. 5 seconds by default.
    ///   - sceneChange: How long the modules may take over an activity change, all together. 2 seconds by default.
    ///   - startOverrides: Start limits for particular modules.
    public init(
        start: Duration = .seconds(10),
        stop: Duration = .seconds(5),
        sceneChange: Duration = .seconds(2),
        startOverrides: [ModuleID: Duration] = [:]
    ) {
        self.start = start
        self.stop = stop
        self.sceneChange = sceneChange
        self.startOverrides = startOverrides
    }

    /// How long `module` may take to start.
    public func startTimeout(for module: ModuleID) -> Duration {
        startOverrides[module] ?? start
    }
}
