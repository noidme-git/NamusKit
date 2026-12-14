import SwiftUI

/// The samples of the components a camera screen and a gallery are made of: the shutter, idle, recording with its
/// progress, and disabled; and pages with dots or segments.
enum MediaSample: String, CaseIterable {
    case shutterButton
    case shutterButtonRecording
    case shutterButtonDisabled
    case carousel
    case carouselSegments
}

/// One of the media samples, drawn over a stand-in for the camera's preview, with the theme above it.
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
        case .carousel:
            pages(style: .dots)
        case .carouselSegments:
            pages(style: .segments(progress: 0.4))
        }
    }

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let pageNames = ["Front", "Side", "Back"].map(MediaSamplePage.init)
    private static let width: CGFloat = 240

    /// Three pages of a product's photos, the second showing, under an indicator in `style`.
    private func pages(style: PageIndicator.Style) -> some View {
        Carousel(Text(verbatim: "Photos"), Self.pageNames, selection: .constant(1), style: style) { page in
            Text(verbatim: page.id)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .surface(.card)
        }
        .frame(width: Self.width, height: Self.width * 3 / 4)
    }
}

/// A page of the carousel samples: its name, which is its identity.
private struct MediaSamplePage: Identifiable {
    let id: String
}
