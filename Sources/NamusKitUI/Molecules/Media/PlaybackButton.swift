import SwiftUI

/// The button that plays and pauses a voice message, a video or a piece of audio, as the player's state asks: Play
/// while it's idle, paused or ended; Pause while it plays; the kit's turning ring while it loads; and Try Again, in the
/// danger tone, once it failed, which plays it again.
///
/// In the app's content it's borderless, in the accent; over a photo or a video it floats on the theme's surface over
/// media, as the ring does, so it reads on any frame. VoiceOver reads it as a button named Play, Pause or Try Again,
/// and Voice Control answers to the same name. Its taps are written by ``IconButton``; the player around it writes
/// what they asked for.
///
/// - Made of: a play and pause button, an ``IconButton``, or a progress view in ``RingProgressViewStyle`` while it
///   loads.
/// - Used by: ``VoiceClipPlayer`` and ``MediaControls``.
struct PlaybackButton: View {
    /// What the button is drawn over.
    enum Backdrop: Hashable, Sendable {
        /// The app's content, such as a message's bubble: the symbol alone.
        case content
        /// A photo or a video: on the theme's surface over media.
        case media
    }

    let state: PlaybackState
    let backdrop: Backdrop
    let play: () -> Void
    let pause: () -> Void

    var body: some View {
        switch state {
        case .loading:
            PlaybackRing(backdrop: backdrop)
        case .playing:
            PlayPauseButton(isPlaying: true, backdrop: backdrop, play: play, pause: pause)
        case .failed:
            IconButton(
                title: Text(KitWords.tryAgain),
                systemImage: "arrow.clockwise",
                style: PlaybackButtonLook.style(over: backdrop, tone: .danger),
                role: nil
            ) {
                play()
            }
        case .idle, .paused, .ended:
            PlayPauseButton(isPlaying: false, backdrop: backdrop, play: play, pause: pause)
        }
    }
}

/// The button that pauses what plays and plays what doesn't: Pause while it plays, Play otherwise, borderless in the
/// app's content and floating over media. VoiceOver reads it as a button named Pause or Play, and Voice Control
/// answers to the same name; its taps are written by ``IconButton``.
///
/// - Made of: an ``IconButton``.
/// - Used by: ``PlaybackButton``, so ``VoiceClipPlayer`` and ``MediaControls``; and ``Carousel``, for pages that move
///   on by themselves.
struct PlayPauseButton: View {
    /// Whether it plays now: the button pauses it.
    let isPlaying: Bool
    let backdrop: PlaybackButton.Backdrop
    let play: () -> Void
    let pause: () -> Void

    var body: some View {
        if isPlaying {
            IconButton(
                title: Text(KitWords.pause),
                systemImage: "pause.fill",
                style: PlaybackButtonLook.style(over: backdrop, tone: nil),
                role: nil
            ) {
                pause()
            }
        } else {
            IconButton(
                title: Text(KitWords.play),
                systemImage: "play.fill",
                style: PlaybackButtonLook.style(over: backdrop, tone: nil),
                role: nil
            ) {
                play()
            }
        }
    }
}

/// How a playback button is drawn: pure value code, which writes nothing to the log.
enum PlaybackButtonLook {
    /// The icon button's style over `backdrop`, in `tone` where one is given: borderless in content, floating on the
    /// theme's surface over media.
    static func style(over backdrop: PlaybackButton.Backdrop, tone: Tone?) -> IconButton.Style {
        switch backdrop {
        case .content: tone.map(IconButton.Style.borderless) ?? .borderless
        case .media: .floating(over: .media, tint: tone)
        }
    }
}

/// The ring a playback button shows while what it plays loads, over a picture on the theme's surface over media.
private struct PlaybackRing: View {
    let backdrop: PlaybackButton.Backdrop

    var body: some View {
        let ring = ProgressView()
            .progressViewStyle(.ring)
            .controlSize(.small)
            .frame(minWidth: HitArea.minimumSize, minHeight: HitArea.minimumSize)
        switch backdrop {
        case .content:
            ring
        case .media:
            ring.surface(.overlayOnMedia, in: Circle())
        }
    }
}
