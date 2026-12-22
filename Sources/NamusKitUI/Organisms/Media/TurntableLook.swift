import NamusKitCore
import SwiftUI

/// Where a turntable is in loading its frames: how many have come, all of them, or a failure.
enum TurntableLoad: Equatable {
    /// Loading, with `loaded` of the frames come so far.
    case loading(loaded: Int)
    /// Every frame, in the app's order.
    case ready([Image])
    /// A frame failed to load, or there's no loader to load it with: the first frame shows alone.
    case failed
}

/// How a turntable loads its frames, which frame a drag or a swipe turns it to, and what VoiceOver hears of it.
///
/// Pure value code but ``loadFrames(_:loader:clock:events:progress:)``, ``ended(from:at:events:)`` and
/// ``adjusted(_:by:count:events:)``, which write to the log.
enum TurntableLook {
    /// The 360° symbol in a corner, which says the item turns: the one a turntable's picture carries in a gallery.
    static let symbol = GalleryItem.Kind.turntableSymbol

    /// What the symbol stands on: the theme's surface over media, whose content colour reads on its own fill, so the
    /// symbol shows over a photo of any colour, as every mark the kit draws over a picture.
    static let symbolSurface = SurfaceRole.overlayOnMedia

    /// Whether the symbol shows in `load`: while the frames load and once they turn; not after a failure, where the
    /// first frame shows alone and nothing turns.
    static func showsSymbol(in load: TurntableLoad) -> Bool {
        load != .failed
    }

    /// The most frames a turntable turns through: one every 10°. Each is kept decoded at the size it's drawn, so it
    /// turns without waiting, and a square frame as wide as a phone takes several megabytes: 36 take a couple of
    /// hundred.
    static let maximumFrames = 36

    /// The frames a turntable turns through, of the app's `frames`: every one, up to ``maximumFrames``; of more,
    /// ``maximumFrames`` of them spread evenly round the item from the first, so a drag across it still turns it once
    /// round.
    static func turning(_ frames: [ImageReference]) -> [ImageReference] {
        guard frames.count > maximumFrames else { return frames }
        return (0..<maximumFrames).map { frames[$0 * frames.count / maximumFrames] }
    }

    /// How many frames a turntable turns through, or the app gave it, as its log writes them, so the count itself is
    /// never written.
    enum Band: String, Sendable {
        case upToTwelve
        case upToThirtySix
        case upToSeventyTwo
        case overSeventyTwo
    }

    /// The band `count` frames fall in.
    static func band(of count: Int) -> Band {
        switch count {
        case ...12: .upToTwelve
        case ...36: .upToThirtySix
        case ...72: .upToSeventyTwo
        default: .overSeventyTwo
        }
    }

    /// The frame a drag that started on frame `start` shows after moving `translation` points across a turntable
    /// `width` wide with `count` frames: a drag across the whole width turns it once round, to the left through the
    /// frames in the app's order, to the right back through them, wrapping both ways. It turns as far as the finger
    /// goes and stops where it stops: no momentum.
    static func frame(from start: Int, translation: CGFloat, width: CGFloat, count: Int) -> Int {
        guard width > 0, count > 0, translation.isFinite else { return start }
        let frames = Int((-translation / width * CGFloat(count)).rounded())
        return wrapped(start + frames, count: count)
    }

    /// How many frames a swipe in VoiceOver turns it: an eighth of a turn, and at least one frame.
    static func step(count: Int) -> Int {
        max(count / 8, 1)
    }

    /// The frame a swipe up, `increment`, or down, `decrement`, turns `index` to, among `count` frames.
    static func stepped(_ index: Int, by direction: TurntableAction, count: Int) -> Int {
        let step = step(count: count)
        switch direction {
        case .increment: return wrapped(index + step, count: count)
        case .decrement: return wrapped(index - step, count: count)
        }
    }

    /// The angle frame `index` of `count` shows, in whole degrees: its share of a whole turn.
    static func degrees(of index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return Int((Double(index) * 360 / Double(count)).rounded())
    }

    /// `degrees` as `locale` writes an angle, such as "90°".
    static func angleWords(degrees: Int, locale: Locale) -> String {
        Measurement(value: Double(degrees), unit: UnitAngle.degrees)
            .formatted(.measurement(width: .narrow, usage: .asProvided).locale(locale))
    }

    /// What a turntable loads for `request`, its frames at the size they're drawn now, after the last load that ended
    /// asked for `settled`: `settled` again, so nothing loads, where it asked for the same frames at a size that covers
    /// the new one, as when bars over the turntable come and go; else `request`, for other frames, or for the frames
    /// in hand at a larger size, or a wider one, as after a rotation.
    static func wanted(_ request: TurntableRequest, settled: TurntableRequest?) -> TurntableRequest {
        guard let settled, settled.covers(request) else { return request }
        return settled
    }

    /// What shows as the load for `request` starts, with `load` showing what the load for `settled` left: frames
    /// already turning keep turning while the same frames load at a new size, so it never flashes back to its ring;
    /// anything else starts again from none.
    static func starting(
        _ load: TurntableLoad,
        for request: TurntableRequest,
        after settled: TurntableRequest?
    ) -> TurntableLoad {
        guard case .ready = load, request.isResize(of: settled) else { return .loading(loaded: 0) }
        return load
    }

    /// What shows once a load ends in `outcome`, with `load` showing while it ran: the outcome, except that frames
    /// already turning stay where the load of sharper ones failed.
    static func finished(_ outcome: TurntableLoad, showing load: TurntableLoad) -> TurntableLoad {
        guard case .ready = load, outcome == .failed else { return outcome }
        return load
    }

    /// Loads the frames `request` asks for through `loader`, one after another in the app's order, each sized for its
    /// pixel size, through the one place the kit's images load, which writes each load as a loaded image does; tells
    /// `progress` how many have come as each does. Once every frame is there, writes to `events` the band of how many
    /// the app gave where it gave more than it turns through, then the band of their count, and returns them; at the
    /// first frame that fails, stops asking and returns the failure; cancelled, as when the turntable goes, returns
    /// nil, still loading.
    @MainActor
    static func loadFrames(
        _ request: TurntableRequest,
        loader: any ImageLoader,
        clock: ViewClock,
        events: TurntableEvents,
        progress: (Int) -> Void
    ) async -> TurntableLoad? {
        var images: [Image] = []
        for frame in request.frames {
            let phase = await LoadedImageLook.load(
                frame,
                loader: loader,
                pixelSize: request.pixelSize,
                stopwatch: clock.stopwatch(),
                events: events.images
            )
            switch phase {
            case .loaded(let image):
                images.append(image)
                progress(images.count)
            case .failed:
                return .failed
            case .loading, .concealed, .empty:
                return nil
            }
        }
        guard !images.isEmpty else { return .failed }
        if request.given > images.count {
            events.tooManyFrames(band(of: request.given))
        }
        events.loaded(band(of: images.count))
        return .ready(images)
    }

    /// What a drag that started on frame `start` and ended on `index` writes to `events`: that it turned, once, where
    /// it did.
    static func ended(from start: Int, at index: Int, events: TurntableEvents) {
        if index != start {
            events.turned()
        }
    }

    /// What a swipe in VoiceOver does: turns `index` a step `direction` among `count` frames, written to `events` as a
    /// drag is.
    static func adjusted(
        _ index: Int,
        by direction: TurntableAction,
        count: Int,
        events: TurntableEvents
    ) -> Int {
        let turned = stepped(index, by: direction, count: count)
        ended(from: index, at: turned, events: events)
        return turned
    }

    /// What VoiceOver hears of a turntable named `label` in `load`, at `angle`: one element named by the app; while
    /// its frames load, "In progress"; once they're there, the angle, adjustable, a swipe up or down turning it a step;
    /// after a failure, the first frame alone, with nothing to turn.
    static func accessibility(label: Text, load: TurntableLoad, angle: String) -> ViewAccessibility {
        switch load {
        case .loading:
            ViewAccessibility(
                element: .ignoringParts,
                label: .words(.given(label)),
                value: InProgressAnnouncement.value
            )
        case .ready:
            ViewAccessibility(
                element: .ignoringParts,
                label: .words(.given(label)),
                value: .given(Text(verbatim: angle)),
                traits: .isImage,
                adjustment: ViewAccessibility.Adjustment(
                    increment: TurntableAction.increment,
                    decrement: TurntableAction.decrement
                )
            )
        case .failed:
            ViewAccessibility(element: .ignoringParts, label: .words(.given(label)), traits: .isImage)
        }
    }

    /// Frame `index` wrapped into `0..<count`, from either side.
    private static func wrapped(_ index: Int, count: Int) -> Int {
        guard count > 0 else { return 0 }
        return ((index % count) + count) % count
    }
}

/// What a turntable asks its loader for: the frames it turns through, of the app's, at the size they're drawn, which
/// ``TurntableLook/wanted(_:settled:)`` keys the load on.
struct TurntableRequest: Hashable {
    /// The frames it turns through, in the app's order: at most ``TurntableLook/maximumFrames`` of them.
    let frames: [ImageReference]
    /// How many frames the app gave: more than ``frames`` where it gave more than a turntable turns through.
    let given: Int
    /// The size each frame is drawn at, in whole pixels.
    let pixelSize: CGSize

    /// The frames a turntable turns through, of the app's `frames`, each drawn `pixelSize` large.
    init(frames: [ImageReference], pixelSize: CGSize) {
        self.frames = TurntableLook.turning(frames)
        given = frames.count
        self.pixelSize = pixelSize
    }

    /// Whether this asks for the frames `previous` asked for, at another size.
    func isResize(of previous: TurntableRequest?) -> Bool {
        guard let previous else { return false }
        return frames == previous.frames && pixelSize != previous.pixelSize
    }

    /// Whether frames loaded for this are sharp enough for `other`: the same frames, at least as large either way.
    func covers(_ other: TurntableRequest) -> Bool {
        frames == other.frames && pixelSize.width >= other.pixelSize.width && pixelSize.height >= other.pixelSize.height
    }

    static func == (lhs: Self, rhs: Self) -> Bool {
        lhs.frames == rhs.frames && lhs.given == rhs.given && lhs.pixelSize == rhs.pixelSize
    }

    func hash(into hasher: inout Hasher) {
        hasher.combine(frames)
        hasher.combine(given)
        hasher.combine(pixelSize.width)
        hasher.combine(pixelSize.height)
    }
}

/// What a swipe in VoiceOver asks of a turntable: a step round.
enum TurntableAction: Hashable, Sendable {
    /// A swipe up: a step on through the frames.
    case increment
    /// A swipe down: a step back through them.
    case decrement
}

/// What a turntable writes to the log, under "ui.turntable": its frames loaded, by the band of their count, after the
/// band of the app's where it gave more than it turns through, and each time people turn it. Never the frames, nor the
/// app's words. Each frame's load is written as a loaded image's is, under its category.
struct TurntableEvents {
    private let log: Log
    /// What each frame's load writes, as a loaded image's does.
    let images: LoadedImageEvents

    /// The category its entries carry.
    static let category = "ui.turntable"

    /// Events written to `log`, under the turntable's category, and its frames' loads under a loaded image's.
    init(log: Log) {
        self.log = log.component(Self.category)
        images = LoadedImageEvents(log: log)
    }

    /// The app gave more frames than a turntable turns through, a count in `band`: it turned through
    /// ``TurntableLook/maximumFrames`` of them.
    func tooManyFrames(_ band: TurntableLook.Band) {
        log.warning("tooManyFrames frames=\(public: band.rawValue)")
    }

    /// Every frame loaded: their count falls in `band`.
    func loaded(_ band: TurntableLook.Band) {
        log.debug("loaded frames=\(public: band.rawValue)")
    }

    /// A person turned it, with a drag or a swipe in VoiceOver.
    func turned() {
        log.info("turned")
    }
}
