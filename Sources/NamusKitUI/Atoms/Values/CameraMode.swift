/// What a ``CameraTemplate`` is for, which it writes to the log as it shows and as it changes.
///
/// The mode names the screen's task; the app fills the slots that task uses, and the camera, its session, AR and face
/// tracking stay the app's.
public enum CameraMode: Sendable, Hashable, CaseIterable {
    /// Take a photo or a video, such as to search by a photo, then adjust the part of it that counts.
    case capture
    /// Follow what the camera sees, with results that change as it moves.
    case live
    /// Find a code or an object, with the app's overlay showing where to aim and what was found.
    case scan
    /// Try a product on, such as a shade of lipstick, chosen in a picker over the camera.
    case tryOn
}
