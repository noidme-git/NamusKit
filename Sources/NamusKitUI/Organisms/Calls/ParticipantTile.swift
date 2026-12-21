import SwiftUI

/// What a person's video in a call shows: their picture moving, nothing because they turned it off, or a still
/// picture while it waits, such as on a weak network.
public enum ParticipantVideo: Sendable, Hashable, CaseIterable {
    /// Their video shows.
    case on // swiftlint:disable:this identifier_name - on and off, the words for a video, read best
    /// They turned their video off: their avatar shows.
    case off
    /// Their video stopped for a while, such as on a weak network: the last picture shows, with a note.
    case paused
}

/// One person in a call: their video, or their avatar while it's off, with their name and marks for being muted and
/// pinned along the bottom, and an outline while they speak.
///
/// The app draws the video itself, in `renderer`, which the tile fills its frame with; the tile never plays or loads
/// video. While the video is off the person's avatar shows instead, on the tile's card surface; while it's paused the
/// renderer's last picture shows under a "Video paused" note. The tile takes the card's shape from the theme, which
/// its video, its avatar's surface and its outline share. The app lays the tiles out, such as in a grid, and sizes
/// each one.
///
/// ```swift
/// ParticipantTile(member.name, image: member.photo, video: member.video, isMuted: member.isMuted,
///                 isSpeaking: member.isSpeaking) {
///     VideoRenderer(track: member.track)
/// }
/// ```
///
/// - States: video on, off, paused; muted; speaking, as a still outline in the accent; pinned.
/// - Interactions: none of its own: the call screen around it decides what a tap on a tile does.
///
/// VoiceOver reads the tile as one element, the name then what it shows, as "Ada, Speaking, Microphone off, Video
/// off, Pinned to the screen". The marks and the note add nothing of their own. The inset of the name and the marks
/// and the avatar's size come from ``ParticipantTileTokens``; the name sits at the leading edge and the pin at the
/// trailing one, mirrored in right-to-left languages, and the name keeps to one line, its end cut short, at every text
/// size.
///
/// It only draws and writes nothing to the log: the call screen writes who joins, leaves and speaks.
///
/// Don't use it for a person outside a call, such as in a list: that's an ``Avatar`` in a ``ListRow``. Don't show
/// who speaks by the outline alone where it matters: VoiceOver says "Speaking".
///
/// - Made of: the app's renderer, an ``Avatar`` with its photo, the name in the theme's caption font over a legibility
///   scrim, ``Icon``s for the marks, an ``InlineNotice`` over media for a pause, and the accent's outline.
/// - Used by: an app's call screens.
public struct ParticipantTile<Renderer: View>: View {
    private let name: String
    private let image: ImageReference?
    private let colorSeed: String?
    private let state: ParticipantTileLook.State
    private let renderer: Renderer

    /// Creates a tile that shows the app's video.
    ///
    /// - Parameters:
    ///   - name: The person's name, shown and read.
    ///   - image: The person's photo, for their avatar while the video is off.
    ///   - colorSeed: What picks their avatar's colour. The name by default.
    ///   - video: What their video shows; off by default.
    ///   - isMuted: Whether their microphone is off.
    ///   - isSpeaking: Whether they're speaking now.
    ///   - isPinned: Whether the person using the app pinned them, so they stay the largest.
    ///   - renderer: The app's view of their video, which fills the tile while it's on or paused.
    public init(
        _ name: String,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        video: ParticipantVideo = .off,
        isMuted: Bool = false,
        isSpeaking: Bool = false,
        isPinned: Bool = false,
        @ViewBuilder renderer: () -> Renderer
    ) {
        self.name = name
        self.image = image
        self.colorSeed = colorSeed
        state = ParticipantTileLook.State(video: video, isMuted: isMuted, isSpeaking: isSpeaking, isPinned: isPinned)
        self.renderer = renderer()
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The tile.
    public var body: some View {
        let metrics = ParticipantTileMetrics(theme.components.participantTile, in: theme)
        let shape = ParticipantTileLook.shape(in: theme)
        // The tile fills its frame whatever the renderer draws, even nothing, so its name and marks always show.
        Color.clear
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay {
                picture(metrics: metrics, in: shape)
            }
            .overlay {
                if ParticipantTileLook.showsPausedNotice(state.video) {
                    InlineNotice(ParticipantTileLook.pausedWords, systemImage: "video.slash.fill", onMedia: true)
                        .padding(metrics.padding)
                }
            }
            .overlay(alignment: .bottom) {
                ParticipantTileCaption(name: name, state: state, padding: metrics.padding)
            }
            .clipShape(shape)
            .overlay {
                shape
                    .strokeBorder(
                        theme.palette.accent.text,
                        lineWidth: theme.borders.emphasized.points(displayScale: displayScale)
                    )
                    .opacity(state.isSpeaking ? 1 : 0)
            }
            .viewAccessibility(ParticipantTileLook.accessibility(name: name, state: state))
    }

    @ViewBuilder private func picture(metrics: ParticipantTileMetrics, in shape: SurfaceShape) -> some View {
        if ParticipantTileLook.showsRenderer(state.video) {
            renderer
        } else {
            Avatar(name, colorSeed: colorSeed, size: metrics.avatarSize)
                .photo(image)
                .environment(\.avatarsNamedAround, true)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .surface(.card, in: shape)
        }
    }
}

extension ParticipantTile where Renderer == EmptyView {
    /// Creates a tile without a video of the app's: the avatar shows, as it does while a video is off.
    ///
    /// - Parameters:
    ///   - name: The person's name, shown and read.
    ///   - image: The person's photo, for their avatar.
    ///   - colorSeed: What picks their avatar's colour. The name by default.
    ///   - video: What their video shows; off by default.
    ///   - isMuted: Whether their microphone is off.
    ///   - isSpeaking: Whether they're speaking now.
    ///   - isPinned: Whether the person using the app pinned them.
    public init(
        _ name: String,
        image: ImageReference? = nil,
        colorSeed: String? = nil,
        video: ParticipantVideo = .off,
        isMuted: Bool = false,
        isSpeaking: Bool = false,
        isPinned: Bool = false
    ) {
        self.init(
            name,
            image: image,
            colorSeed: colorSeed,
            video: video,
            isMuted: isMuted,
            isSpeaking: isSpeaking,
            isPinned: isPinned
        ) {
            EmptyView()
        }
    }
}

/// The name and the marks along the tile's bottom, over the scrim.
private struct ParticipantTileCaption: View {
    let name: String
    let state: ParticipantTileLook.State
    let padding: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(spacing: theme.spacing.xSmall) {
            if state.isMuted {
                Icon(systemImage: "mic.slash.fill", coloring: .inherited, textStyle: .caption)
            }
            // The font alone: the scrim colours the words, so they read on any picture.
            Text(verbatim: name)
                .textStyle(.caption)
                .lineLimit(1)
                .frame(maxWidth: .infinity, alignment: .leading)
            if state.isPinned {
                Icon(systemImage: "pin.fill", coloring: .inherited, textStyle: .caption)
            }
        }
        .padding(padding)
        .frame(maxWidth: .infinity)
        .legibilityScrim(edge: .bottom)
    }
}

/// What the tile shows and how VoiceOver reads it: pure value code.
enum ParticipantTileLook {
    /// A tile's shape in `theme`: the card's, since a tile without video is drawn on the card surface. Its video and
    /// its avatar's surface are cut to it, its outline follows it, and a grid's tiles take it for their focus and
    /// their count of people without room.
    static func shape(in theme: ResolvedTheme) -> SurfaceShape {
        theme.corners.shape(for: .card)
    }

    /// What the tile shows of the person.
    struct State: Hashable {
        /// What their video shows.
        let video: ParticipantVideo
        /// Whether their microphone is off.
        let isMuted: Bool
        /// Whether they're speaking now.
        let isSpeaking: Bool
        /// Whether they're pinned.
        let isPinned: Bool

        /// What a tile shows of a person whose video shows `video`.
        init(video: ParticipantVideo, isMuted: Bool = false, isSpeaking: Bool = false, isPinned: Bool = false) {
            self.video = video
            self.isMuted = isMuted
            self.isSpeaking = isSpeaking
            self.isPinned = isPinned
        }
    }

    /// Whether the app's renderer fills the tile: while the video is on, or paused on its last picture.
    static func showsRenderer(_ video: ParticipantVideo) -> Bool {
        video != .off
    }

    /// Whether the "Video paused" note shows over the picture.
    static func showsPausedNotice(_ video: ParticipantVideo) -> Bool {
        video == .paused
    }

    /// What VoiceOver hears of the tile: one element that only shows, the name, then what it shows of them in the
    /// order a listener needs it.
    static func accessibility(name: String, state: State) -> ViewAccessibility {
        var parts: [Text] = []
        if state.isSpeaking {
            parts.append(Text(speakingWords))
        }
        if state.isMuted {
            parts.append(Text(mutedWords))
        }
        switch state.video {
        case .on: break
        case .off: parts.append(Text(videoOffWords))
        case .paused: parts.append(Text(pausedWords))
        }
        if state.isPinned {
            parts.append(Text(pinnedWords))
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(.given(Text(verbatim: name))),
            value: SpokenList.joined(parts).map { .given($0) }
        )
    }

    /// "Speaking": the person is talking now.
    static var speakingWords: LocalizedStringResource {
        LocalizedStringResource(
            "Speaking",
            bundle: #bundle,
            comment: "VoiceOver's word for a person's tile in a call, after their name: they're talking now."
        )
    }

    /// "Microphone off": the person's microphone is off.
    static var mutedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Microphone off",
            bundle: #bundle,
            comment: "VoiceOver's words for a person's tile in a call, after their name: their microphone is off."
        )
    }

    /// "Video off": the person turned their camera off.
    static var videoOffWords: LocalizedStringResource {
        LocalizedStringResource(
            "Video off",
            bundle: #bundle,
            comment: "VoiceOver's words for a person's tile in a call, after their name: they turned their camera off."
        )
    }

    /// "Video paused": the person's video stopped for a while, such as on a weak network.
    static var pausedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Video paused",
            bundle: #bundle,
            comment: """
                A note over a person's video in a call, and what VoiceOver reads after their name: their video \
                stopped for a while, such as on a weak network, and shows its last picture.
                """
        )
    }

    /// "Pinned to the screen": the person using the app pinned this person, so they stay the largest.
    static var pinnedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Pinned to the screen",
            bundle: #bundle,
            comment: """
                VoiceOver's word for a person's tile in a call, after their name: the person using the app pinned \
                them, so their tile stays the largest.
                """
        )
    }
}

/// The lengths and size a tile is drawn with, from its tokens over the theme.
struct ParticipantTileMetrics: Hashable {
    /// The inset of the name and the marks from the tile's edges.
    let padding: CGFloat
    /// The size of the avatar while the video is off.
    let avatarSize: Avatar.Size

    /// The metrics of a tile with `tokens` in `theme`.
    init(_ tokens: ParticipantTileTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.small)
        avatarSize = tokens.avatarSize ?? .large
    }
}

#Preview("Participant tile") {
    ThemesPreview {
        HStack {
            ParticipantTile("Ada Lovelace", video: .on, isSpeaking: true) {
                MediaBackdrop { Color.clear }
            }
            ParticipantTile("Grace Hopper", isMuted: true, isPinned: true)
            ParticipantTile("Alan Turing", video: .paused) {
                MediaBackdrop { Color.clear }
            }
        }
        .frame(height: 200)
    }
}
