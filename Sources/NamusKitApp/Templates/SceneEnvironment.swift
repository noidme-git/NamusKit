import NamusKitCore
import SwiftUI

extension SceneActivity {
    /// The activity SwiftUI's scene phase stands for. A phase SwiftUI adds later counts as inactive: on screen, but
    /// not to be taken as taking input.
    public init(_ phase: ScenePhase) {
        switch phase {
        case .active: self = .active
        case .inactive: self = .inactive
        case .background: self = .background
        @unknown default: self = .inactive
        }
    }
}

extension EnvironmentValues {
    /// The app's clock, as the app model's stopwatch, which an ``AppRoot`` installs; nil outside one.
    ///
    /// Read it in a view's actions and tasks to wait on the app's clock rather than the system's, so tests and
    /// previews that pass a clock they move by hand move the views' timers too.
    @Entry public var stopwatch: Stopwatch?
}
