import NamusKitCore
import SwiftUI

/// An item people turn round by dragging across it: the app's photos of it, taken a few degrees apart all the way
/// round, shown one at a time as the finger moves.
///
/// The app passes its frames in order round the item and a name for the view. The turntable loads every frame
/// through the app's ``ImageLoader``, as a ``LoadedImage`` loads its image, one after another, with a ring that fills
/// as they come; then a drag across its whole width turns the item once round, frame by frame, and it stops where the
/// finger stops, with no momentum. The 360° symbol in its corner says it turns. Where a frame fails to load, the first
/// frame shows alone, as a loaded image. It takes the space it's given, the frames fitted inside it; the app sizes
/// it, such as in a ``ProductGallery``'s viewer.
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
/// It writes to the log under "ui.turntable", at debug its frames loaded, by the band of their count, and at info a
/// turn, once for each drag and each swipe. Never the frames, nor the app's words. Each frame's load is written as a
/// loaded image's is, under "ui.loaded-image".
///
/// Don't use it for a gallery of different photos: that's a ``ProductGallery`` or a ``Carousel``.
///
/// - Made of: the frames, loaded as a ``LoadedImage`` loads, a ring in ``RingProgressViewStyle`` while they load, a
///   ``LoadedImage`` of the first frame after a failure, and an ``Icon`` of the 360° symbol.
/// - Used by: an app's product pages, in a ``ProductGallery``'s viewer.
public struct Turntable: View {
    private let frames: [ImageReference]
    private let label: Text

    /// Creates a turntable of the app's frames.
    ///
    /// - Parameters:
    ///   - frames: The app's photos of the item, taken a few degrees apart in order all the way round.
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
    /// The frame showing.
    @State private var index = 0
    /// The frame a drag started on, while one goes on.
    @State private var dragStart: Int?

    /// The turntable.
    public var body: some View {
        let events = TurntableEvents(log: log)
        let angle = TurntableLook.angleWords(
            degrees: TurntableLook.degrees(of: index, count: frames.count),
            locale: locale
        )
        let accessibility = TurntableLook.accessibility(label: label, load: load, angle: angle)
        GeometryReader { proxy in
            let size = proxy.size
            let request = TurntableRequest(
                frames: frames,
                pixelSize: LoadedImageRequest.pixelSize(size, scale: displayScale)
            )
            content(width: size.width, events: events)
                .frame(width: size.width, height: size.height)
                .task(id: request) {
                    await start(request, events: events)
                }
        }
        .overlay(alignment: .topTrailing) {
            Icon(systemImage: TurntableLook.symbol)
                .padding(theme.spacing.small)
        }
        .viewAccessibility(accessibility) { (action: TurntableAction) in
            if case .ready(let images) = load {
                index = TurntableLook.adjusted(index, by: action, count: images.count, events: events)
            }
        }
    }

    @ViewBuilder
    private func content(width: CGFloat, events: TurntableEvents) -> some View {
        switch load {
        case .loading(let loaded):
            ProgressView(value: Double(loaded), total: Double(max(frames.count, 1)))
                .progressViewStyle(RingProgressViewStyle())
        case .ready(let images):
            images[min(index, images.count - 1)]
                .resizable()
                .scaledToFit()
                .contentShape(Rectangle())
                .gesture(turn(width: width, count: images.count, events: events))
        case .failed:
            LoadedImage(frames.first, contentMode: .fit, failure: .placeholder)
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

    /// Loads the frames `request` asks for, from the first again, showing how many have come.
    private func start(_ request: TurntableRequest, events: TurntableEvents) async {
        guard let loader else {
            load = .failed
            return
        }
        load = .loading(loaded: 0)
        let loaded = await TurntableLook.loadFrames(request, loader: loader, clock: clock, events: events) { count in
            load = .loading(loaded: count)
        }
        guard !Task.isCancelled, let loaded else { return }
        if case .ready(let images) = loaded {
            index = min(index, images.count - 1)
        }
        load = loaded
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
