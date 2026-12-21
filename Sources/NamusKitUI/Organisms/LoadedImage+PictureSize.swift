import SwiftUI

/// The size a loaded image draws its picture at, as it tells the views around it once the picture shows, where its view
/// asks it to measure: inside its frame where the picture fits it, past it one way where the picture fills it, cropped;
/// nil while no picture shows, and from any image that doesn't measure. A ``ZoomableImage`` asks its own picture, and
/// keeps a magnified photo to the picture's own edges by it, not the frame's.
struct LoadedPictureSizeKey: PreferenceKey {
    static let defaultValue: CGSize? = nil

    /// The first picture's size, for a view with more than one loaded image below it.
    static func reduce(value: inout CGSize?, nextValue: () -> CGSize?) {
        value = value ?? nextValue()
    }
}

/// Measures the loaded picture it's applied to, where `isMeasured`, and tells the views around it the size it's drawn
/// at; adds nothing where it isn't, so only the image a view asks measures itself.
struct LoadedPictureMeasure: ViewModifier {
    /// Whether the image's view asked it to measure its picture.
    let isMeasured: Bool
    /// The size the picture is drawn at, as last laid out.
    @Binding var size: CGSize?

    func body(content: Content) -> some View {
        if isMeasured {
            content
                .onGeometryChange(for: CGSize.self, of: \.size) { size = $0 }
                .preference(key: LoadedPictureSizeKey.self, value: size)
        } else {
            content
        }
    }
}
