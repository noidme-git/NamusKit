import NamusKitCore
import SwiftUI

/// An item people turn round by dragging across it: the app's photos of it, taken a few degrees apart all the way
/// round, shown one at a time as the finger moves.
///
/// The app passes its frames in order round the item and a name for the view. The turntable loads every frame
/// through the app's ``ImageLoader``, as a ``LoadedImage`` loads its image, one after another, with a ring that fills
/// as they come; then a drag across its whole width turns the item once round, frame by frame, and it stops where the
/// finger stops, with no momentum. The 360° symbol in its corner says it turns, on the theme's surface over media so
/// it shows on any photo. Where a frame fails to load, the first frame shows alone, as a loaded image, with no symbol.
/// It takes the space it's given, the frames fitted inside it; the app sizes it, such as in a ``ProductGallery``'s
/// viewer. Once its frames turn, a new size, such as when the viewer's bars come and go or the screen rotates, keeps
/// them turning: a smaller one loads nothing, and a larger one loads them again, sharper, behind the frames in hand,
/// which stay if that load fails.
///
/// It turns through 36 frames at most, as each is kept in memory decoded, at the largest size it's been drawn, so it
/// turns without waiting: a square frame as wide as a phone takes several megabytes, and 36 of them a couple of
/// hundred. Given more, it turns through 36 of them, one every 10°, spread evenly round the item from the first.
///
/// ```swift
/// Turntable(frames: product.turntableFrames, label: Text("360-degree view of the shoe"))
///     .frame(height: 320)
/// ```
///
/// - States: loading its frames, with how many have come; ready; turning; failed, the first frame alone.
/// - Interactions: a drag turns it.
///
/// VoiceOver reads it as one image named by the app, "In progress" while its frames load, then adjustable, with its
/// angle in degrees as its value: a swipe up or down turns it an eighth of the way round. The frames are photos, so
/// they're never mirrored; the symbol sits in the trailing corner, so it moves to the other side in right-to-left
/// languages.
///
/// It writes to the log under "ui.turntable", at debug its frames loaded, by the band of their count, after a warning
/// with the band of the app's where it gave more than it turns through, and at info a turn, once for each drag and
/// each swipe. Never the frames, nor the app's words. Each frame's load is written as a loaded image's is, under
/// "ui.loaded-image".
///
/// Don't use it for a gallery of different photos: that's a ``ProductGallery`` or a ``Carousel``.
///
/// - Made of: the frames, loaded as a ``LoadedImage`` loads, a ring in ``RingProgressViewStyle`` while they load, a
///   ``LoadedImage`` of the first frame after a failure, and an ``Icon`` of the 360° symbol on the
///   ``SurfaceRole/overlayOnMedia`` surface, in a circle.
/// - Used by: ``MediaViewer``, for a turntable a ``ProductGallery`` opens full screen, and an app's product pages.
public struct Turntable: View {
    private let frames: [ImageReference]
    private let label: Text

    /// Creates a turntable of the app's frames.
    ///
    /// - Parameters:
    ///   - frames: The app's photos of the item, taken a few degrees apart in order all the way round. It turns
    ///     through 36 at most, as each is kept decoded at the size it's drawn: of more, 36 spread evenly round.
    ///   - label: VoiceOver's name for the view, such as "360-degree view of the shoe".
    public init(frames: [ImageReference], label: Text) {
        self.frames = frames
        self.label = label
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @Environment(\.viewClock) private var clock
    @Environment(\.displayScale) private var displayScale
    @Environment(\.locale) private var locale
    @EnvironmentLog private var log
    @State private var load = TurntableLoad.loading(loaded: 0)
    /// What the last load that ended asked for, the frames in hand among them: nothing loads again for it.
    @State private var settled: TurntableRequest?
    /// The frame showing.
    @State private var index = 0
    /// The frame a drag started on, while one goes on.
    @State private var dragStart: Int?

    /// The turntable.
    public var body: some View {
        let events = TurntableEvents(log: log)
        GeometryReader { proxy in
            let size = proxy.size
            // Keyed on the frames: a size the frames in hand cover loads nothing.
            let wanted = TurntableLook.wanted(
                TurntableRequest(frames: frames, pixelSize: LoadedImageRequest.pixelSize(size, scale: displayScale)),
                settled: settled
            )
            // One stack in every state, which holds the load's task. Each state in it is a view of its own kind, as
            // VoiceOver reads it, adjustable only once the frames turn. Hung on them, the task went with each as the
            // ring gave way to the frames, so the frames, once loaded, started loading again.
            ZStack {
                content(turning: wanted.frames, size: size, events: events)
            }
            .task(id: wanted) {
                await start(wanted, events: events)
            }
        }
        .overlay(alignment: .topTrailing) {
            if TurntableLook.showsSymbol(in: load) {
                Icon(systemImage: TurntableLook.symbol, coloring: .inherited)
                    .padding(theme.spacing.xSmall)
                    .surface(TurntableLook.symbolSurface, in: Circle())
                    .padding(theme.spacing.small)
            }
        }
    }

    /// The turntable of the frames it turns through, `turning`, as its load stands, `size` large, read by VoiceOver as
    /// one element named by the app: the ring while the frames load; the frame showing, adjustable, once they turn; the
    /// first frame alone after a failure.
    @ViewBuilder
    private func content(turning: [ImageReference], size: CGSize, events: TurntableEvents) -> some View {
        let angle = TurntableLook.angleWords(
            degrees: TurntableLook.degrees(of: index, count: turning.count),
            locale: locale
        )
        let accessibility = TurntableLook.accessibility(label: label, load: load, angle: angle)
        switch load {
        case .loading(let loaded):
            ProgressView(value: Double(loaded), total: Double(max(turning.count, 1)))
                .progressViewStyle(RingProgressViewStyle())
                .frame(width: size.width, height: size.height)
                .viewAccessibility(accessibility)
        case .ready(let images):
            images[min(index, images.count - 1)]
                .resizable()
                .scaledToFit()
                .contentShape(Rectangle())
                .gesture(turn(width: size.width, count: images.count, events: events))
                .frame(width: size.width, height: size.height)
                .viewAccessibility(accessibility) { (action: TurntableAction) in
                    index = TurntableLook.adjusted(index, by: action, count: images.count, events: events)
                }
        case .failed:
            LoadedImage(turning.first, contentMode: .fit, failure: .placeholder)
                .frame(width: size.width, height: size.height)
                .viewAccessibility(accessibility)
        }
    }

    /// A drag that turns the item as far as the finger goes, written once as it ends.
    private func turn(width: CGFloat, count: Int, events: TurntableEvents) -> some Gesture {
        DragGesture()
            .onChanged { value in
                let start = dragStart ?? index
                dragStart = start
                let translation = value.translation.width
                index = TurntableLook.frame(from: start, translation: translation, width: width, count: count)
            }
            .onEnded { _ in
                if let start = dragStart {
                    TurntableLook.ended(from: start, at: index, events: events)
                }
                dragStart = nil
            }
    }

    /// Loads the frames `request` asks for, unless the last load that ended asked for it too: from the first again,
    /// showing how many have come, or, for the frames in hand at a new size, behind them as they turn.
    private func start(_ request: TurntableRequest, events: TurntableEvents) async {
        guard request != settled else { return }
        guard let loader else {
            load = .failed
            settled = request
            return
        }
        load = TurntableLook.starting(load, for: request, after: settled)
        let outcome = await TurntableLook.loadFrames(request, loader: loader, clock: clock, events: events) { count in
            // The ring counts the frames as they come; frames already turning show no ring.
            if case .loading = load {
                load = .loading(loaded: count)
            }
        }
        guard !Task.isCancelled, let outcome else { return }
        load = TurntableLook.finished(outcome, showing: load)
        settled = request
        if case .ready(let images) = load {
            index = min(index, images.count - 1)
        }
    }
}

#Preview {
    ThemesPreview {
        Turntable(
            frames: (1...8).map { ImageReference(id: "frame-\($0)") },
            label: Text(verbatim: "360-degree view of the shoe")
        )
        .frame(width: 300, height: 300)
    }
}
