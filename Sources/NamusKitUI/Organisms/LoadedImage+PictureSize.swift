import SwiftUI

/// The size a loaded image draws its picture at, as it tells the views around it once the picture shows: inside its
/// frame where the picture fits it, past it one way where the picture fills it, cropped; nil while no picture shows. A
/// ``ZoomableImage`` keeps a magnified photo to the picture's own edges by it, not the frame's.
struct LoadedPictureSizeKey: PreferenceKey {
    static let defaultValue: CGSize? = nil

    /// The first picture's size, for a view with more than one loaded image below it.
    static func reduce(value: inout CGSize?, nextValue: () -> CGSize?) {
        value = value ?? nextValue()
    }
}
