import SwiftUI

/// What stands for a card while it loads: a square block for its picture, as wide as the card, then two lines of
/// blocks for its words, the second half as long.
///
/// It's shown inside a container marked with `skeleton(_:)`, which pulses its blocks with the others and reads them
/// all to VoiceOver as one "Loading" element. It writes nothing to the log: the view that loads the cards writes its
/// loads.
///
/// - Made of: ``SkeletonBlock``s.
/// - Used by: ``GridTemplate``, for each card of its grid while the app's cards load, and ``Shelf``, for each card of
///   its row.
struct PlaceholderCard: View {
    /// How wide the card is, in points: the side of its square picture.
    let side: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            SkeletonBlock(height: side)
            SkeletonBlock()
            HStack(spacing: 0) {
                SkeletonBlock()
                Spacer(minLength: 0)
                    .frame(maxWidth: .infinity)
            }
        }
    }
}
