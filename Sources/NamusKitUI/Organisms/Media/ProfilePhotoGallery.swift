import NamusKitCore
import SwiftUI

/// A person's photos on their profile, one at a time, with a bar for each above which the current one fills: a swipe
/// or a tap on a photo's trailing half goes on, a tap on its leading half goes back, and a photo the person viewing may
/// not see yet stays hidden, with why and the way to ask for it.
///
/// The app passes the profile's photos, each visible or concealed, as ``ProfileSummary/Photo``, and where the concealed
/// ones stand: hidden (``GateState/locked``), asked for (``GateState/requested``), or allowed, once the app has the
/// photos to show. A concealed photo shows a lock over the blurred preview the app made, with the app's message, such
/// as "Asha shares her photos on request", and, where the app gives one, a button to ask, such as "Request photos",
/// which says "Requested" once asked; it never shows the photo itself, which the app should keep off the device until
/// it's allowed. Its halves lie over the hidden photo as over any other, down to where the photo ends, so the message
/// and the button under it keep their taps. A photo that fails to load shows the failed placeholder, which a tap loads
/// again; its halves give way to it, and the bars and a swipe still page. A profile with no photos shows the empty
/// placeholder in their place, as its ``ProfileTile`` does.
///
/// ```swift
/// @State private var photo = 0
///
/// ProfilePhotoGallery(
///     profile.photos,
///     selection: $photo,
///     access: photoAccess,
///     message: Text("Asha shares her photos on request"),
///     requestTitle: Text("Request photos")
/// ) {
///     requests.askForPhotos(of: profile.id)
/// }
/// .aspectRatio(3 / 4, contentMode: .fit)
/// ```
///
/// - States: all visible, some concealed, asked for, one photo, a photo that failed to load, no photos.
/// - Interactions: a swipe across the photos; a tap on a photo's leading or trailing half, a concealed one's too, or
///   on a failed photo, which loads it again; a tap, a drag or the arrow keys on the bars; the request button.
///
/// VoiceOver reads the gallery as a group named "Photos", holding the current photo by its label, then the bars, "Page,
/// 2 of 5", which a swipe up or down moves to the next photo or the one before; the halves are left to the bars. A
/// concealed photo reads its message in its place, then the request button. The halves follow the layout direction:
/// in right-to-left languages a tap on the right half goes back. The space between the photos and the bars comes from
/// ``CarouselTokens``; the message and button from ``GatedContentTokens``.
///
/// It writes to the log under "ui.profile-photo-gallery": at info each tap on a half, with its side. Its pages write
/// under "ui.carousel", its concealed photos and their button under "ui.gated-content", and its loads under
/// "ui.loaded-image". Never what's in a photo.
///
/// Don't use it for a product's photos, which open full screen and show small pictures to jump between: that's a
/// ``ProductGallery``.
///
/// - Made of: a ``Carousel`` with segments, a ``LoadedImage`` for each photo, and ``GatedContent`` around a concealed
///   one; an ``ImagePlaceholder`` where there are none.
/// - Used by: ``ProfileCard``, and an app's profile screens.
public struct ProfilePhotoGallery: View {
    private let photos: [ProfileSummary.Photo]
    private let selection: Binding<Int>
    private let access: GateState
    private let reason: GateReason
    private let message: Text?
    private let requestTitle: Text?
    private let onRequest: (() -> Void)?

    /// Creates a profile's photo gallery.
    ///
    /// - Parameters:
    ///   - photos: The profile's photos, in order, each visible or concealed.
    ///   - selection: The current photo's index, from 0.
    ///   - access: Where the concealed photos stand: hidden by default.
    ///   - reason: Why they're hidden: until the person asks, by default.
    ///   - message: Why a concealed photo is hidden, in the app's words, shown under it; none by default.
    ///   - requestTitle: What the button that asks for the photos says, such as "Request photos"; none by default.
    ///   - onRequest: What the button does; no button without it. None by default.
    public init(
        _ photos: [ProfileSummary.Photo],
        selection: Binding<Int>,
        access: GateState = .locked,
        reason: GateReason = .request,
        message: Text? = nil,
        requestTitle: Text? = nil,
        onRequest: (() -> Void)? = nil
    ) {
        self.photos = photos
        self.selection = selection
        self.access = access
        self.reason = reason
        self.message = message
        self.requestTitle = requestTitle
        self.onRequest = onRequest
    }

    @EnvironmentLog private var log

    /// The gallery: the photos, or the placeholder where there are none.
    public var body: some View {
        if photos.isEmpty {
            ProfilePhotoPlaceholder()
        } else {
            let events = ProfilePhotoGalleryEvents(log: log)
            Carousel(
                Text(KitWords.photos),
                photos,
                selection: selection,
                style: .segments(progress: 1)
            ) { photo in
                page(photo, events: events)
            }
        }
    }

    /// The page `photo` shows on, with its halves to tap, writing their taps to `events`: a visible photo under them,
    /// or a concealed one with why and the way to ask, the halves over the hidden photo alone, from the top down to
    /// where it ends, so the message and the request button under it keep their taps.
    @ViewBuilder
    func page(_ photo: ProfileSummary.Photo, events: ProfilePhotoGalleryEvents) -> some View {
        let tap = { (side: ProfilePhotoGalleryLook.Side) in
            ProfilePhotoGalleryLook.tap(side, selection: &selection.wrappedValue, count: photos.count, events: events)
        }
        switch photo {
        case .visible(_, let image):
            ProfilePhotoPage(image: image, onTap: tap)
        case .concealed(_, let preview):
            concealed(preview: preview)
                .overlayPreferenceValue(GatedContentBounds.self, alignment: .top) { hidden in
                    if let hidden {
                        GeometryReader { proxy in
                            ProfilePhotoHalves(onTap: tap)
                                .frame(height: proxy[hidden].maxY)
                        }
                    }
                }
        }
    }

    /// A concealed photo in the gate the app describes: with its button where the app gives one.
    private func concealed(preview: ImageReference?) -> some View {
        GatedContent(
            state: access,
            reason: reason,
            message: message ?? Text(ConcealedLook.hidden),
            actionTitle: requestTitle,
            action: onRequest
        ) {
            LoadedImage(nil, preview: preview)
        }
    }
}

/// A visible photo's page: the photo, and over it its leading and trailing halves, each a tap that goes back or on, in
/// the layout's direction, while its load hasn't failed. A photo that failed shows the failed placeholder, a button
/// that loads it again, which the halves would cover: there a tap tries again, and the bars and a swipe still page.
struct ProfilePhotoPage: View {
    let image: ImageReference
    let onTap: (ProfilePhotoGalleryLook.Side) -> Void

    /// Where the photo's load is, as the photo reports it.
    @State private var stage = LoadedImageStage.loading

    var body: some View {
        LoadedImage(image)
            .overlay {
                if ProfilePhotoGalleryLook.showsHalves(at: stage) {
                    ProfilePhotoHalves(onTap: onTap)
                }
            }
            .hearsLoadedImage($stage)
    }
}

/// A photo's leading and trailing halves, side by side in the layout's direction, each a tap that goes back or on:
/// over a visible photo, and over a concealed one's blurred preview. VoiceOver skips them for the bars.
struct ProfilePhotoHalves: View {
    let onTap: (ProfilePhotoGalleryLook.Side) -> Void

    var body: some View {
        HStack(spacing: 0) {
            ForEach(ProfilePhotoGalleryLook.Side.allCases, id: \.self) { side in
                Color.clear
                    .contentShape(.rect)
                    .onTapGesture {
                        onTap(side)
                    }
            }
        }
        .viewAccessibility(ProfilePhotoGalleryLook.halvesAccessibility)
    }
}

/// What shows in a profile's photos' place where it has none: the empty image placeholder, which VoiceOver skips. The
/// one place it's decided, so a tile, a card and a gallery show the same.
struct ProfilePhotoPlaceholder: View {
    var body: some View {
        ImagePlaceholder(.empty)
    }
}

/// Which way a tap on a profile's photo goes, and what VoiceOver hears of the halves.
enum ProfilePhotoGalleryLook {
    /// A photo's half, in the layout's direction.
    enum Side: Hashable, Sendable, CaseIterable {
        /// The leading half, which goes back a photo.
        case leading
        /// The trailing half, which goes on a photo.
        case trailing
    }

    /// What VoiceOver hears of the halves: nothing; the bars under the photos page by a swipe up or down.
    static let halvesAccessibility = ViewAccessibility.hidden

    /// Whether a visible photo whose load is at `stage` takes the halves over it: not once its load failed, so a tap
    /// reaches the failed placeholder, which loads it again.
    static func showsHalves(at stage: LoadedImageStage) -> Bool {
        stage != .failed
    }

    /// The photo a tap on `side` goes to from `index`, of `count`: one back or on, never past either end.
    static func step(from index: Int, side: Side, count: Int) -> Int {
        guard count > 0 else { return 0 }
        let current = min(max(index, 0), count - 1)
        let next = side == .leading ? current - 1 : current + 1
        return min(max(next, 0), count - 1)
    }

    /// What a tap on `side` does: writes it to `events`, then moves `selection` a photo back or on.
    static func tap(_ side: Side, selection: inout Int, count: Int, events: ProfilePhotoGalleryEvents) {
        events.halfTapped(side)
        selection = step(from: selection, side: side, count: count)
    }
}

/// What a profile's photo gallery writes to the log, under "ui.profile-photo-gallery": each tap on a photo's half, with
/// its side. Never what's in a photo.
struct ProfilePhotoGalleryEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.profile-photo-gallery"

    /// Events written to `log`, under the gallery's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped a photo's `side`.
    func halfTapped(_ side: ProfilePhotoGalleryLook.Side) {
        log.info("halfTapped side=\(name: side)")
    }
}

#Preview("Profile photo gallery") {
    ThemesPreview {
        ProfilePhotoGallery(
            [.visible(id: "1", image: ImageReference(id: "1")), .concealed(id: "2", preview: nil)],
            selection: .constant(0)
        )
        .frame(width: 300, height: 400)
    }
}
