import SwiftUI

/// The samples of the molecules a camera screen is made of: the shutter, idle, recording with its progress, and
/// disabled.
enum MediaSample: String, CaseIterable {
    case shutterButton
    case shutterButtonRecording
    case shutterButtonDisabled
}

/// One of the media molecules' samples, drawn over a stand-in for the camera's preview, with the theme above it.
struct MediaSampleView: View {
    let sample: MediaSample

    var body: some View {
        switch sample {
        case .shutterButton:
            MediaBackdrop {
                ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
            }
        case .shutterButtonRecording:
            MediaBackdrop {
                ShutterButton(isRecording: .constant(true), recordingProgress: 0.4) {} onVideoStart: {} onVideoStop: {}
            }
        case .shutterButtonDisabled:
            MediaBackdrop {
                ShutterButton(isRecording: .constant(false)) {} onVideoStart: {} onVideoStop: {}
                    .disabled(true)
            }
        }
    }
}
