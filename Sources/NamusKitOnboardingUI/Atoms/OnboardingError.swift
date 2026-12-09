import NamusKitCore

/// What went wrong in an onboarding flow.
public enum OnboardingError: Error, Equatable, Sendable {
    /// The system couldn't show its prompt for the permission, such as when the app may not ask for it here. The
    /// person can try again, skip the step, or turn the permission on later in Settings.
    case requestFailed(Permission)
}

extension OnboardingError: LoggableError {
    /// The case and the permission, such as `OnboardingError.requestFailed notifications`.
    public var logDescription: String {
        switch self {
        case .requestFailed(let permission): "OnboardingError.requestFailed \(permission.rawValue)"
        }
    }
}
