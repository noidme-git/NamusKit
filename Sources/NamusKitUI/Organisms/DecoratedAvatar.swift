import NamusKitCore
import SwiftUI

/// An ``Avatar`` with what the kit draws on it: the person's photo loaded through the app's loader, a ring around it,
/// a dot while the person is online, and a button that changes the picture, in any combination.
///
/// Make one with `photo(_:)`, `presence(_:)`, `ring(_:)` or `editable(action:)` on an ``Avatar``, and add the others
/// with the same methods here, in any order: each adds its part, or replaces the one it already has. The parts share
/// one layout: the photo in the circle, the ring outside it, the dot on the edge of the ring, or of the circle without
/// one, and the edit button at the bottom trailing corner. Each part's look comes from its own tokens,
/// ``AvatarRingTokens``, ``AvatarPresenceTokens`` and ``AvatarEditableTokens``.
///
/// ```swift
/// Avatar(contact.name, colorSeed: contact.id)
///     .photo(contact.photo)
///     .ring(.segments(seen: contact.updates.map(\.isSeen)))
///     .presence(contact.presence)
/// ```
///
/// VoiceOver reads the circle, its ring and its dot as one element: the name, then the ring's value and "Online",
/// as each part says; the edit button is read after it, on its own. The photo's loads write what every loaded image's
/// do, under "ui.loaded-image"; nothing else is written: the other parts show what the app gives, and the edit
/// button, an ``IconButton``, writes its taps.
///
/// Don't build one yourself: start from an ``Avatar``.
///
/// - Made of: an ``Avatar``, with its photo from `\.imageLoader`, a ``SegmentedRing`` or a progress ring, an
///   ``IndicatorDot`` and an ``IconButton``.
/// - Used by: `photo(_:)`, `presence(_:)`, `ring(_:)` and `editable(action:)` on ``Avatar``, and an app's conversation
///   rows, update lists, profile cards and profile editors.
public struct DecoratedAvatar: View {
    private let avatar: Avatar
    private var photoShown: ImageReference?
    private var presenceShown: Presence?
    private var ringShown: AvatarRing?
    private var editAction: (() -> Void)?

    /// `avatar`, with nothing on it yet.
    init(_ avatar: Avatar) {
        self.avatar = avatar
    }

    /// Shows the person's photo, loaded through the app's ``ImageLoader``, as `photo(_:)` on ``Avatar`` does.
    ///
    /// - Parameter reference: The photo to load; nil for none, which keeps the initials.
    public func photo(_ reference: ImageReference?) -> DecoratedAvatar {
        var decorated = self
        decorated.photoShown = reference
        return decorated
    }

    /// Marks the avatar with a dot while the person is online, as `presence(_:)` on ``Avatar`` does.
    ///
    /// - Parameter presence: Whether the person is around, as the app may show it.
    public func presence(_ presence: Presence) -> DecoratedAvatar {
        var decorated = self
        decorated.presenceShown = presence
        return decorated
    }

    /// Draws a ring around the avatar, as `ring(_:)` on ``Avatar`` does.
    ///
    /// - Parameter ring: What the ring shows.
    public func ring(_ ring: AvatarRing) -> DecoratedAvatar {
        var decorated = self
        decorated.ringShown = ring
        return decorated
    }

    /// Adds the button that changes the picture, as `editable(action:)` on ``Avatar`` does.
    ///
    /// - Parameter action: What the button does, such as opening the app's photo picker.
    public func editable(action: @escaping () -> Void) -> DecoratedAvatar {
        var decorated = self
        decorated.editAction = action
        return decorated
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale
    @Environment(\.imageLoader) private var loader
    @Environment(\.viewClock) private var clock
    @EnvironmentLog private var log
    @TextScale(relativeTo: .body) private var textScale
    @State private var loadedPhoto: KeptImage?

    /// The avatar and what's on it.
    public var body: some View {
        let request = AvatarPhotoLook.request(
            for: photoShown,
            diameter: avatar.size.diameter(density: theme.density, textScale: textScale),
            displayScale: displayScale
        )
        parts
            .task(id: request) {
                await loadPhoto(request)
            }
    }

    /// The circle and its parts, with the edit button where there is one.
    @ViewBuilder
    private var parts: some View {
        if let editAction {
            circle
                .overlay(alignment: .bottomTrailing) {
                    AvatarEditableLook.button(tokens: theme.components.avatarEditable, action: editAction)
                        .controlSize(AvatarEditableLook.controlSize(for: avatar.size))
                }
                .viewAccessibility(AvatarEditableLook.accessibility)
        } else {
            circle
        }
    }

    /// The avatar, with its photo once it's loaded for the reference it shows now.
    private var drawnAvatar: Avatar {
        guard let photo = KeptImage.kept(loadedPhoto, for: photoShown) else { return avatar }
        return avatar.showing(photo.image)
    }

    /// Loads the photo `request` asks for, showing the photo ``AvatarPhotoLook/photo(_:for:showing:)`` says as the
    /// load starts and once it ends: the photo of another person, in a reused row, is dropped at once, and one loaded
    /// at another size stays until the new one arrives. A load cancelled for a newer one changes nothing.
    private func loadPhoto(_ request: LoadedImageRequest) async {
        show(AvatarPhotoLook.photo(for: photoShown, showing: loadedPhoto))
        guard let photoShown else { return }
        let loaded = await AvatarPhotoLook.load(
            photoShown,
            loader: loader,
            pixelSize: request.pixelSize,
            stopwatch: clock.stopwatch(),
            events: LoadedImageEvents(log: log)
        )
        guard !Task.isCancelled else { return }
        show(AvatarPhotoLook.photo(loaded, for: photoShown, showing: loadedPhoto))
    }

    /// Shows `photo` where it isn't the one showing already, so a load that changes nothing draws nothing again.
    private func show(_ photo: KeptImage?) {
        if photo != loadedPhoto {
            loadedPhoto = photo
        }
    }

    /// The avatar inside its ring, with its dot: one element for VoiceOver.
    private var circle: some View {
        let gap = TokenSafety.spacing(theme.components.avatarRing.gap, in: theme, standard: theme.spacing.xxSmall)
        let ringRoom = ringShown.map { ring in
            let widest = AvatarRingLook.widestThickness(
                of: ring,
                borders: theme.borders,
                differentiatesWithoutColor: theme.differentiatesWithoutColor
            )
            return gap + widest.points(displayScale: displayScale)
        } ?? 0
        let outerDiameter = avatar.size.diameter(density: theme.density, textScale: textScale) + 2 * ringRoom
        return drawnAvatar
            .padding(ringRoom)
            .overlay {
                if let ringShown {
                    drawnRing(ringShown)
                }
            }
            .overlay(alignment: .bottomTrailing) {
                if presenceShown?.isOnline == true {
                    dot(centredAt: AvatarPresenceLook.centreInset(forDiameter: outerDiameter))
                }
            }
            .viewAccessibility(DecoratedAvatarLook.accessibility(presence: presenceShown, ring: ringShown))
    }

    /// The ring around the avatar: its updates, as a segmented ring draws them, or how far something has gone, in the
    /// theme's emphasized edge. The circle's element reads the ring's words, so the segmented ring's own are hidden.
    @ViewBuilder
    private func drawnRing(_ ring: AvatarRing) -> some View {
        switch ring {
        case .segments(let seen):
            SegmentedRing(seen: seen)
                .viewAccessibility(.hidden)
        case .progress(let fraction, let tone):
            let thickness = theme.borders.emphasized.points(displayScale: displayScale)
            RingRenderer(
                track: theme.palette.fill,
                trackThickness: .points(thickness),
                arcs: [
                    RingRenderer.Arc(
                        start: 0,
                        end: AvatarRingLook.shownFraction(fraction),
                        color: theme.palette[tone].text,
                        thickness: .points(thickness)
                    )
                ]
            )
        }
    }

    /// The presence dot, cut out of the picture in the colour of the surface around the avatar, its centre
    /// `inset` points in from the bottom and the trailing edges, where the circle crosses the diagonal, and never past
    /// the avatar's frame.
    private func dot(centredAt inset: CGFloat) -> some View {
        let tokens = theme.components.avatarPresence
        let cutOut = AvatarPresenceLook.cutOutWidth(theme.borders).points(displayScale: displayScale)
        return IndicatorDot(tone: tokens.tone ?? .success, size: AvatarPresenceLook.dotSize(for: avatar.size))
            .padding(cutOut)
            .background {
                Color.clear.surface(SurfaceRequest(role: tokens.cutOutSurface ?? .background), in: SurfaceShape.circle)
            }
            .alignmentGuide(.trailing) { dot in
                AvatarPresenceLook.guide(dotLength: dot.width, centreInset: inset)
            }
            .alignmentGuide(.bottom) { dot in
                AvatarPresenceLook.guide(dotLength: dot.height, centreInset: inset)
            }
    }
}

/// What VoiceOver hears of a decorated avatar's circle.
enum DecoratedAvatarLook {
    /// What VoiceOver hears of an avatar with `presence` and `ring`: the name and the parts as one element. The ring
    /// reads its words, such as "2 new", "All seen" or a progress ring's share, and the dot "Online", one after the
    /// other where both show, such as "2 new, Online".
    @MainActor
    static func accessibility(presence: Presence?, ring: AvatarRing?) -> ViewAccessibility {
        let ringValue = ring.flatMap(AvatarRingLook.value)
        let presenceValue = presence.flatMap(AvatarPresenceLook.value)
        let value: ViewAccessibility.Words? = switch (ringValue, presenceValue) {
        case (let ring?, .some):
            .given(SpokenList.joined([ring, Text(AvatarPresenceLook.onlineWords)]) ?? ring)
        case (let ring?, nil):
            .given(ring)
        case (nil, let presence?):
            presence
        case (nil, nil):
            nil
        }
        return ViewAccessibility(element: .combined, value: value)
    }
}

#Preview("Decorated avatar") {
    ThemesPreview {
        Avatar("Ada Lovelace").ring(.segments(seen: [true, false])).presence(.online)
        Avatar("Grace Hopper", size: .large).presence(.online).ring(.progress(0.4, tone: .warning))
        Avatar("Alan Turing", size: .extraLarge).presence(.online).editable {}
    }
}
