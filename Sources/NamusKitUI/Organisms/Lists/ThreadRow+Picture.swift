import SwiftUI

/// A conversation row's picture, in the square the row's avatar takes, so the words line up whichever shows: the
/// avatar; or, for a subject with a photo, the photo at the top leading corner and the avatar, smaller, on its bottom
/// trailing corner, with its presence dot, cut out of the photo in the surface the row sits on. The photo tells the
/// row where its load is, for VoiceOver's "Try Again".
struct ThreadRowPicture: View {
    let thread: ThreadSummary
    /// The avatar's size, whose square the picture takes.
    let size: Avatar.Size
    /// Where the subject photo's load is: the row's, for its VoiceOver actions.
    @Binding var photoStage: LoadedImageStage
    /// The times VoiceOver's "Try Again" asked to load the subject's photo again: the row's.
    let retries: Int

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @TextScale(relativeTo: .body) private var textScale

    var body: some View {
        if let photo = thread.subject?.image {
            let picture = ThreadRowLook.SubjectPicture(
                side: size.diameter(density: theme.density, textScale: textScale),
                cutOut: CutOutLook.width(theme.borders, displayScale: displayScale)
            )
            ZStack(alignment: .topLeading) {
                LoadedImage(photo, failure: .placeholder, retries: retries)
                    .frame(width: picture.photoSide, height: picture.photoSide)
                    .hearsLoadedImage($photoStage)
                avatar(size: picture.avatarSize)
                    .cutOut(on: theme.components.avatarPresence.cutOutSurface ?? .background, in: .circle)
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .bottomTrailing)
            }
            .frame(width: picture.side, height: picture.side)
            .viewAccessibility(ThreadRowLook.subjectPictureAccessibility)
        } else {
            avatar(size: size)
                .viewAccessibility(ThreadRowLook.leadingAccessibility)
        }
    }

    /// The other person's or the group's avatar at `size`, with their photo and presence.
    private func avatar(size: Avatar.Size) -> some View {
        Avatar(thread.title, colorSeed: thread.colorSeed, size: size)
            .photo(thread.image)
            .presence(thread.avatarPresence)
            .environment(\.avatarsNamedAround, true)
    }
}

extension ThreadRowLook {
    /// Where a subject's photo and the avatar on its corner go in the picture's square: pure value code.
    struct SubjectPicture: Equatable {
        /// The share of the square's side the photo takes.
        static let photoShare: CGFloat = 0.8
        /// The share of the square's side the avatar and its ring take.
        static let avatarShare: CGFloat = 0.5

        /// The square's side: the avatar's drawn diameter.
        let side: CGFloat
        /// The photo's side, at the top leading corner: a picture's length, on a whole point.
        let photoSide: CGFloat
        /// The room the avatar and its ring take at the bottom trailing corner: a diameter, on the 2-point grid.
        let avatarRoom: CGFloat
        /// The avatar's diameter inside its ring.
        let avatarDiameter: CGFloat

        /// The avatar's size on the photo's corner: its diameter, fixed, whose nearest named size picks what sits on
        /// it, so its presence dot is the small one, 6 points, at the standard text sizes, and the regular one, 8, at
        /// the largest.
        var avatarSize: Avatar.Size {
            .custom(diameter: avatarDiameter)
        }

        /// The picture in a square `side` points across, with a ring `cutOut` points wide round the avatar.
        init(side: CGFloat, cutOut: CGFloat) {
            self.side = side
            photoSide = Theme.Density.Grid.wholePoint.rounded(side * Self.photoShare)
            avatarRoom = Theme.Density.Grid.twoPoint.rounded(side * Self.avatarShare)
            avatarDiameter = max(avatarRoom - 2 * cutOut, 0)
        }
    }

    /// What VoiceOver hears of a subject's picture: one part, read after the row's words, the avatar's "Online", then
    /// the photo's label where the app gives one, and why it doesn't show, where it doesn't.
    static let subjectPictureAccessibility = ViewAccessibility(element: .combined, sortPriority: -1)
}
