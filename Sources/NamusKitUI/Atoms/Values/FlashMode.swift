/// When a camera's flash fires, as the app's camera sets it: what ``CaptureControls``' flash button shows and moves
/// through.
///
/// The kit runs no camera: the app reads the mode and sets its own camera's flash to it.
///
/// ```swift
/// @State private var flash = FlashMode.automatic
///
/// CaptureControls(isRecording: $isRecording, flash: $flash, ...) { CameraPreview(session) }
///     .onChange(of: flash) { _, mode in camera.setFlash(mode) }
/// ```
public enum FlashMode: Sendable, Hashable, CaseIterable {
    /// The flash never fires.
    case off
    /// The flash fires for every photo.
    case on // swiftlint:disable:this identifier_name - off, on and automatic, a camera's words, read best
    /// The camera fires the flash when the light is low.
    case automatic
}
