/// Which of the device's cameras a video call uses.
public enum CameraPosition: Sendable, Hashable, CaseIterable {
    /// The camera on the screen's side, facing the person.
    case front
    /// The camera on the back, facing away.
    case back

    /// The other camera.
    public var flipped: CameraPosition {
        switch self {
        case .front: .back
        case .back: .front
        }
    }

    /// The position's name, for logs.
    var logName: String {
        switch self {
        case .front: "front"
        case .back: "back"
        }
    }
}
