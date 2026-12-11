/// The build a project is checked for. Some problems are warnings while an app is developed and errors in what
/// ships, such as a screen nothing reaches: App Review must be able to reach every screen.
public enum BuildConfiguration: String, Hashable, Sendable, CaseIterable {
    /// A development build: problems that don't stop the app running are warnings.
    case debug
    /// A build that ships: a screen nothing reaches is an error.
    case release
}
