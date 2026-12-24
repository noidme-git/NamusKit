import NamusKitCore
import SwiftUI

/// The control over a photo, video or file on its way: download with its size, a ring while it moves with a button to
/// stop it, and try again once it failed.
///
/// ```swift
/// thumbnail
///     .overlay {
///         TransferOverlay(attachment.transfer) {
///             downloads.start(attachment)
///         } onCancel: {
///             downloads.cancel(attachment)
///         } onRetry: {
///             downloads.retry(attachment)
///         }
///     }
/// ```
///
/// - States: the six of ``TransferState``. Not started or stopped: a download button, with the size when the app knows
///   it, or a send button for something the person sends. Waiting: a turning ring and a stop button. Moving: the ring
///   filling with its progress and a stop button. Failed: a try again button. Complete: nothing, so the media shows.
///   Everything sits on the theme's shade over media, in a circle, so it reads on any picture.
/// - Directions: a download, the default, for what arrives, or an upload for what the person sends (``Direction``).
///
/// VoiceOver reads it as one button: "Download, 2.4 MB", "Cancel Download, 40 percent", "Cancel Download, Waiting" or
/// "Try Again"; a double tap does what the button shows. Voice Control answers to the button's words. It announces
/// the end of a transfer a person started, stopped or tried again with its button, as "Download complete" or
/// "Download failed"; one the app runs on its own, such as photos it downloads as they arrive, ends without a word, so
/// a conversation's downloads never break into what VoiceOver reads. It takes taps over at least
/// ``HitArea/minimumSize``, and the button shows the theme's focus ring.
///
/// It writes to the log under "ui.transfer-overlay": at info, each tap, as download, send, cancel or retry; at debug,
/// each change of state, a moving transfer once for each quarter of its progress; never the file, its name or its
/// size.
///
/// Don't put it over a file that shows no picture: ``FileCard`` draws the same control beside the file's name, without
/// the shade.
///
/// - Made of: an ``IconButton`` to start, stop or try again, a progress view with ``RingProgressViewStyle``, and the
///   size in a text role, on the theme's surface over media.
/// - Used by: ``FileCard``, ``MediaThumbnail``, ``PhotoSlotGrid``, and an app's photos and videos in conversations.
public struct TransferOverlay: View {
    /// Which way a file goes.
    public enum Direction: Sendable, Hashable, CaseIterable {
        /// Arriving: the person downloads it.
        case download
        /// Leaving: the person sends it.
        case upload
    }

    private let state: TransferState
    private let direction: Direction
    private let onStart: () -> Void
    private let onCancel: () -> Void
    private let onRetry: () -> Void
    private var backdrop = TransferBackdrop.media

    /// Creates a transfer overlay.
    ///
    /// - Parameters:
    ///   - state: Where the file is, as the app's transfer code reports it.
    ///   - direction: Which way it goes; a download by default.
    ///   - onStart: What download, or send, does.
    ///   - onCancel: What stop does, while it waits or moves.
    ///   - onRetry: What try again does, after a failure.
    public init(
        _ state: TransferState,
        direction: Direction = .download,
        onStart: @escaping () -> Void,
        onCancel: @escaping () -> Void,
        onRetry: @escaping () -> Void
    ) {
        self.state = state
        self.direction = direction
        self.onStart = onStart
        self.onCancel = onCancel
        self.onRetry = onRetry
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    /// Whether a person acted on the transfer with its button since it last ended.
    @State private var following = TransferFollowing()

    /// The overlay, or nothing once the transfer is complete: no room at all, though it stays to hear the transfer end.
    public var body: some View {
        let state = state.resolved
        let tokens = theme.components.transferOverlay
        let look = TransferOverlayLook(state: state, direction: direction)
        let phase = TransferOverlayLook.Phase(state)
        ZStack {
            if let button = look.button {
                VStack(spacing: theme.spacing.xxSmall) {
                    ZStack {
                        switch look.ring {
                        case .absent:
                            EmptyView()
                        case .turning:
                            ProgressView()
                                .progressViewStyle(.ring(tone: tokens.resolvedRingTone))
                        case .filling(let fraction):
                            ProgressView(value: fraction)
                                .progressViewStyle(.ring(tone: tokens.resolvedRingTone))
                        }
                        IconButton(
                            title: Text(button.name),
                            systemImage: button.systemImage,
                            style: backdrop.buttonStyle,
                            role: nil
                        ) {
                            tap(button.action)
                        }
                    }
                    if case .notStarted(let byteCount?) = state {
                        Text(byteCount: byteCount)
                            .textLook(TextLook(.caption, usesMonospacedDigits: true, coloring: .inherited))
                    }
                }
                .modifier(TransferShade(isShaded: backdrop.isShaded))
                .controlSize(tokens.resolvedControlSize)
                .viewAccessibility(look.accessibility) { (action: TransferOverlayLook.Action) in
                    tap(action)
                }
                .padding(.leading, backdrop.spacing)
            }
        }
        .background {
            Color.clear
                .onChange(of: phase) { previous, phase in
                    phaseChanged(from: previous, to: phase)
                }
        }
        .holdsControls(look.button != nil)
    }

    /// The overlay drawn on `backdrop`: over media, as it is by default, or on a card, such as a file's, its spacing
    /// after the card's other parts. The card keeps it in place, as media does, so it hears the transfer complete.
    func drawn(on backdrop: TransferBackdrop) -> TransferOverlay {
        var drawn = self
        drawn.backdrop = backdrop
        return drawn
    }

    /// What a tap on the button does: follows the transfer for the person, writes the tap, then runs it.
    private func tap(_ action: TransferOverlayLook.Action) {
        following.tapped()
        Self.perform(action, direction: direction, events: TransferOverlayEvents(log: log)) { action in
            switch action {
            case .start: onStart()
            case .cancel: onCancel()
            case .retry: onRetry()
            }
        }
    }

    /// Writes a change of phase, and announces a transfer the person acted on that finished or failed.
    private func phaseChanged(from previous: TransferOverlayLook.Phase, to phase: TransferOverlayLook.Phase) {
        TransferOverlayEvents(log: log).phaseChanged(phase)
        guard var words = following.step(from: previous, to: phase, direction: direction) else {
            return
        }
        words.locale = locale
        announcer.announce(String(localized: words))
    }

    /// What the button's `action` does: writes it to `events`, then hands it to `run`, which runs the app's closure
    /// for it.
    static func perform(
        _ action: TransferOverlayLook.Action,
        direction: TransferOverlay.Direction,
        events: TransferOverlayEvents,
        run: (TransferOverlayLook.Action) -> Void
    ) {
        events.tapped(action, direction: direction)
        run(action)
    }
}

/// The theme's shade over media around the control, so it reads on any picture; nothing on a card.
private struct TransferShade: ViewModifier {
    let isShaded: Bool

    @Environment(\.resolvedTheme) private var theme

    func body(content: Content) -> some View {
        if isShaded {
            content
                .padding(theme.spacing.xSmall)
                .surface(.overlayOnMedia, in: theme.corners.control)
        } else {
            content
        }
    }
}

extension Text {
    /// A size in bytes, as the locale writes a file's size: "2.4 MB".
    fileprivate init(byteCount: Int) {
        self.init(Int64(byteCount), format: .byteCount(style: .file))
    }
}

#Preview("Transfer overlay") {
    ThemesPreview {
        MediaBackdrop {
            HStack {
                TransferOverlay(.notStarted(byteCount: 2_400_000), onStart: {}, onCancel: {}, onRetry: {})
                TransferOverlay(.waiting, onStart: {}, onCancel: {}, onRetry: {})
                TransferOverlay(.transferring(progress: 0.4), onStart: {}, onCancel: {}, onRetry: {})
                TransferOverlay(.failed, direction: .upload, onStart: {}, onCancel: {}, onRetry: {})
            }
            HStack {
                TransferOverlay(
                    .notStarted(byteCount: 2_400_000),
                    direction: .upload,
                    onStart: {},
                    onCancel: {},
                    onRetry: {}
                )
                TransferOverlay(.cancelled, onStart: {}, onCancel: {}, onRetry: {})
                TransferOverlay(.cancelled, direction: .upload, onStart: {}, onCancel: {}, onRetry: {})
            }
        }
    }
}
