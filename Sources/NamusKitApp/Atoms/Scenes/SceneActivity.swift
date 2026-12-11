/// How much the app is in use: in front and taking input, visible without input, or in the background.
///
/// It's the app's activity as a whole, worked out from every open scene: the most active scene decides, so a second
/// window moving to the background doesn't tell modules the app has. Modules hear it through
/// ``Module/sceneActivityChanged(to:)``. The cases are ordered from least to most active.
public enum SceneActivity: Int, Sendable, Comparable, CaseIterable, CustomStringConvertible {
    /// Nothing of the app is on screen.
    case background
    /// On screen but not taking input, as while the app switcher shows or a call's banner covers it.
    case inactive
    /// On screen and taking input.
    case active

    /// Whether `lhs` is less active than `rhs`.
    public static func < (lhs: SceneActivity, rhs: SceneActivity) -> Bool {
        lhs.rawValue < rhs.rawValue
    }

    /// The case's name: "background", "inactive" or "active".
    public var description: String {
        switch self {
        case .background: "background"
        case .inactive: "inactive"
        case .active: "active"
        }
    }
}
