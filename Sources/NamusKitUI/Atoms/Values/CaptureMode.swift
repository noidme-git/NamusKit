/// What a camera's shutter takes with a tap: a photo or a video, as ``CaptureControls``' mode picker chooses it, and
/// as a ``ShutterButton`` takes it.
///
/// The kit runs no camera: the app reads the mode and sets its own camera up for it, such as for a photo's size or a
/// video's.
///
/// ```swift
/// @State private var mode = CaptureMode.photo
///
/// CaptureControls(isRecording: $isRecording, mode: $mode, ...) { CameraPreview(session) }
///     .onChange(of: mode) { _, mode in camera.prepare(for: mode) }
/// ```
public enum CaptureMode: Sendable, Hashable, CaseIterable {
    /// A tap takes a photo, and a press held records a video until the finger lifts.
    case photo
    /// A tap starts a video, and the next tap stops it.
    case video
}
