/// One step of an onboarding flow, which the app shows as one screen.
///
/// The kit knows what each step is for, and the app decides what its screen says. A flow lists its steps in an
/// ``OnboardingPolicy``, in the order they show.
public enum OnboardingStep: Sendable, Hashable, Identifiable {
    /// What the app is, and what it does for the person.
    case welcome
    /// The person sets up how they appear, such as the name they go by.
    case profile
    /// An explanation of why the app asks for a permission, then the system's prompt, as ``PermissionState`` describes.
    case permission(Permission)
    /// A step of the app's own, such as choosing a theme, named by a stable identifier like `"theme"`.
    ///
    /// The identifier is what the saved progress remembers the step by, so keep it the same from one version of the
    /// app to the next. Logs write it only redacted.
    case custom(String)
    /// The end: what's ready, and the way into the app.
    case finish

    /// A stable identifier for the step, such as `"welcome"`, `"permission.location"` or `"custom.theme"`: what the
    /// saved progress remembers the step by.
    public var id: String {
        switch self {
        case .welcome: "welcome"
        case .profile: "profile"
        case .permission(let permission): "permission.\(permission.rawValue)"
        case .custom(let name): "custom.\(name)"
        case .finish: "finish"
        }
    }

    /// The permission the step asks for; nil for a step that asks for none.
    public var permission: Permission? {
        if case .permission(let permission) = self { permission } else { nil }
    }
}
