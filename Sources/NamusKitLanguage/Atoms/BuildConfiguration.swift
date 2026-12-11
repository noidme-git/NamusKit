/// The build a project is checked for. Some problems are warnings while an app is developed and errors in what
/// ships, such as a screen nothing reaches: App Review must be able to reach every screen.
public enum BuildConfiguration: String, Hashable, Sendable, CaseIterable {
    /// A development build: problems that don't stop the app running are warnings.
    case debug
    /// A build that ships: a screen nothing reaches is an error.
    case release

    /// The configuration this kit was compiled in: debug in a build with `DEBUG` set, as Xcode's and SwiftPM's debug
    /// builds are, and release otherwise.
    static var compiled: BuildConfiguration {
        #if DEBUG
        .debug
        #else
        .release
        #endif
    }

    /// The configuration a project asked to be checked as `self` is checked in, in a build compiled as `built`: a
    /// release build checks as release whatever it's asked, so a shipped app can't relax the checks App Review
    /// relies on.
    func checked(in built: BuildConfiguration) -> BuildConfiguration {
        built == .release ? .release : self
    }
}
