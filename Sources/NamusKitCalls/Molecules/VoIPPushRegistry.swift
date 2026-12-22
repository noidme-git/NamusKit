import Foundation

/// The system's VoIP push registry as ``PushKitSource`` uses it: PushKit's on an iOS device, and a fake in tests, so
/// the rules the source keeps run, and are tested, anywhere.
///
/// Every member is used on the main actor. What the registry hands back, a token, its end or a push, reaches the
/// source through its own methods, on the main actor too.
@MainActor
protocol VoIPPushRegistry: AnyObject {
    /// The device's VoIP push token as the system has it now; nil while it has none.
    var pushToken: Data? { get }
    /// Whether the app asks for VoIP pushes. Each change goes to the system.
    var wantsPushes: Bool { get set }
}
