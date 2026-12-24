import NamusKitUI
import SwiftUI

/// The shop's banner art, as the home's hero and a landing's top show it: two points wide for each point of its
/// height, read by what it's for. One part for both, so the two draw the shop's art alike.
///
/// It's drawn as every loaded image is, with nothing of its own: its corners are the ``LoadedImage``'s, the theme's
/// card corners unless the app's loaded-image tokens leave images unclipped.
struct ShopBannerArt: View {
    /// The width of the art for each point of its height.
    private static let aspectRatio: CGFloat = 2

    /// The art.
    let art: ImageReference

    var body: some View {
        LoadedImage(art)
            .aspectRatio(Self.aspectRatio, contentMode: .fit)
    }
}
