import NamusKitCore
import Synchronization
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct LoadedImageTests {
    static let reference = ImageReference(id: "person-42-photo", accessibilityLabel: Text(verbatim: "Profile photo"))
    static let size = CGSize(width: 144, height: 192)

    /// Loads `reference` through `loader`, as the view does, writing to `log`.
    static func run(
        _ reference: ImageReference?,
        loader: (any ImageLoader)?,
        clock: AdvancingClock = AdvancingClock(),
        log: MoleculeLog
    ) async -> LoadedImagePhase {
        await LoadedImageLook.run(
            reference,
            loader: loader,
            pixelSize: size,
            stopwatch: Stopwatch(clock),
            events: LoadedImageEvents(log: log.log)
        )
    }

    @Test("A load writes its start, with the reference redacted, and how long it took on the injected clock")
    func loads() async throws {
        let log = MoleculeLog()
        let clock = AdvancingClock()
        let loader = FakeImageLoader(.image, clock: clock, takes: .milliseconds(120))
        let phase = await Self.run(Self.reference, loader: loader, clock: clock, log: log)
        guard case .loaded = phase else {
            Issue.record("loaded: \(phase)")
            return
        }
        let entries = log.sink.entries
        #expect(entries.map(\.level) == [.debug, .debug])
        let start = try #require(entries.first?.message)
        #expect(start.hasPrefix("loading ref="))
        #expect(!start.contains(Self.reference.id))
        #expect(entries.last?.message == "loaded ms=120")
        #expect(loader.pixelSizes == [Self.size])
    }

    @Test("A failed load shows the failed placeholder and writes the error's summary at warning")
    func fails() async {
        let log = MoleculeLog()
        let phase = await Self.run(Self.reference, loader: FakeImageLoader(.failure), log: log)
        #expect(phase == .failed)
        let failure = log.sink.entries.last
        #expect(failure?.level == .warning)
        #expect(failure?.message == "loadFailed error=FakeLoadFailure.offline")
        #expect(LogCoverageTests.hasEntryShape(failure?.message ?? ""))
    }

    @Test("A cancelled load stays loading and writes no outcome")
    func cancelled() async {
        let log = MoleculeLog()
        let phase = await Self.run(Self.reference, loader: FakeImageLoader(.cancelled), log: log)
        #expect(phase == .loading)
        #expect(log.sink.entries.map(\.message).allSatisfy { $0.hasPrefix("loading") })
    }

    @Test("Without a reference it's concealed and loads nothing; without a loader it falls back, at notice")
    func withoutReferenceOrLoader() async {
        let concealedLog = MoleculeLog()
        let loader = FakeImageLoader(.image)
        #expect(await Self.run(nil, loader: loader, log: concealedLog) == .concealed)
        #expect(concealedLog.sink.entries.isEmpty)
        #expect(loader.pixelSizes.isEmpty)
        let fallbackLog = MoleculeLog()
        #expect(await Self.run(Self.reference, loader: nil, log: fallbackLog) == .empty)
        #expect(fallbackLog.written == [LogCoverageTests.Written(.notice, "fallback reason=noLoader")])
    }

    @Test("A preview that fails writes so at debug and shows nothing; a cancelled one writes nothing")
    func preview() async {
        let log = MoleculeLog()
        let events = LoadedImageEvents(log: log.log)
        let failed = await LoadedImageLook.preview(
            Self.reference,
            loader: FakeImageLoader(.failure),
            pixelSize: Self.size,
            events: events
        )
        #expect(failed == nil)
        let cancelled = await LoadedImageLook.preview(
            Self.reference,
            loader: FakeImageLoader(.cancelled),
            pixelSize: Self.size,
            events: events
        )
        #expect(cancelled == nil)
        #expect(log.written == [LogCoverageTests.Written(.debug, "previewFailed")])
    }

    @Test("A preview shows only for the reference it came from: a new preview, or none, drops the last one's")
    func previewKeptForItsOwnReference() {
        let loaded = LoadedPreview(id: "first", image: Image(systemName: "photo"))
        #expect(LoadedPreview.kept(loaded, for: ImageReference(id: "first"))?.id == "first")
        #expect(LoadedPreview.kept(loaded, for: ImageReference(id: "second")) == nil, "never another image's preview")
        #expect(LoadedPreview.kept(loaded, for: nil) == nil)
        #expect(LoadedPreview.kept(nil, for: ImageReference(id: "first")) == nil)
    }

    @Test("What shows: concealed without a reference, the placeholder without a loader, else the load's phase")
    func shown() {
        #expect(LoadedImagePhase.shown(.failed, hasReference: false, hasLoader: true) == .concealed)
        #expect(LoadedImagePhase.shown(.failed, hasReference: true, hasLoader: false) == .empty)
        #expect(LoadedImagePhase.shown(.failed, hasReference: true, hasLoader: true) == .failed)
        #expect(LoadedImagePhase.shown(.loading, hasReference: true, hasLoader: true) == .loading)
    }

    @Test("A retry writes the tap at info and asks for a new load; a new size or attempt is a new request")
    func retry() {
        let log = MoleculeLog()
        let attempt = MoleculeValue(0)
        LoadedImageLook.retry(attempt: attempt.binding, events: LoadedImageEvents(log: log.log))
        #expect(attempt.value == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "retryTapped")])
        let pixels = LoadedImageRequest.pixelSize(CGSize(width: 72.2, height: 96), scale: 3)
        #expect(pixels == CGSize(width: 217, height: 288))
        let first = LoadedImageRequest(referenceID: "a", previewID: nil, attempt: 0, pixelSize: Self.size)
        #expect(first != LoadedImageRequest(referenceID: "a", previewID: nil, attempt: 1, pixelSize: Self.size))
        #expect(first != LoadedImageRequest(referenceID: "a", previewID: nil, attempt: 0, pixelSize: .zero))
    }

    @Test("VoiceOver reads a loaded image by its label, as an image; one without a label is hidden")
    func imageWords() {
        let labelled = LoadedImageLook.imageAccessibility(label: Text(verbatim: "Profile photo"))
        #expect(AccessibilityWords(labelled).label == "Profile photo")
        #expect(labelled.traits == .isImage)
        #expect(LoadedImageLook.imageAccessibility(label: nil) == .hidden)
    }

    @Test("A failed image is a button read with its label and Couldn't load, a hint, and the focus ring's chrome")
    func retryButton() {
        let button = LoadedImageRetryButton(label: Text(verbatim: "Profile photo")) {}
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(LoadedImageLook.retryAccessibility))
        #expect(AccessibilityWords(LoadedImageLook.retryAccessibility).hint == "Tries loading it again")
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        let words = applied.map(AccessibilityWords.init)
        #expect(words.contains { $0.value == "Couldn't load" })
    }

    @Test(
        "Concealed, without a loader and failed, it draws inside its frame in both directions, in every theme",
        arguments: Theme.Family.allCases, MoleculeDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        // The failed placeholder as the image draws it, in the image's clip.
        let clip = LoadedImageLook.clipShape(
            LoadedImageTokens(),
            in: ResolvedTheme(theme: family.theme, settings: .standard)
        )
        let views: [AnyView] = [
            AnyView(LoadedImage(nil)),
            AnyView(LoadedImage(Self.reference)),
            AnyView(LoadedImageRetryButton(label: nil) {}.clipShape(clip))
        ]
        for view in views {
            try MoleculeDirection.expectDraws(view, width: 72, height: 96, family: family, direction: direction)
        }
    }

    @Test("It clips to the theme's card shape, or to a rectangle where its tokens turn that off")
    func clipShape() {
        let theme = ResolvedTheme(theme: .elevated, settings: .standard)
        #expect(LoadedImageLook.clipShape(LoadedImageTokens(), in: theme) == theme.corners.shape(for: .card))
        #expect(LoadedImageLook.clipShape(LoadedImageTokens(isClipped: false), in: theme) == .rectangle)
    }

    @Test("Its placeholders stay inside its frame at the largest text size", arguments: ScriptRenderingTests.textSizes)
    func largestText(textSize: DynamicTypeSize) throws {
        try MoleculeScripts.expectInside(LoadedImage(nil).frame(height: 96), textSize: textSize, width: 72)
        try MoleculeScripts.expectInside(
            LoadedImageRetryButton(label: nil) {}.frame(height: 96),
            textSize: textSize,
            width: 72
        )
    }
}

/// Why a fake load failed.
enum FakeLoadFailure: Error {
    case offline
}

/// A loader that hands back a symbol, fails or is cancelled, taking `takes` on `clock`, and keeps the sizes asked for.
final class FakeImageLoader: ImageLoader {
    /// What a load does.
    enum Outcome: Sendable {
        case image
        case failure
        case cancelled
    }

    private let outcome: Outcome
    private let clock: AdvancingClock
    private let takes: Duration
    private let asked = Mutex<[CGSize]>([])

    init(_ outcome: Outcome, clock: AdvancingClock = AdvancingClock(), takes: Duration = .zero) {
        self.outcome = outcome
        self.clock = clock
        self.takes = takes
    }

    /// The pixel sizes loads asked for, first first.
    var pixelSizes: [CGSize] {
        asked.withLock { $0 }
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        asked.withLock { $0.append(pixelSize) }
        clock.advance(by: takes)
        switch outcome {
        case .image: return Image(systemName: "photo")
        case .failure: throw FakeLoadFailure.offline
        case .cancelled: throw CancellationError()
        }
    }
}

/// A clock that moves only when a test moves it: what a ``Stopwatch`` reads in a test.
final class AdvancingClock: Clock, Sendable {
    /// A reading of the clock: how far it has moved.
    struct Instant: InstantProtocol {
        let offset: Duration

        func advanced(by duration: Duration) -> Instant {
            Instant(offset: offset + duration)
        }

        func duration(to other: Instant) -> Duration {
            other.offset - offset
        }

        static func < (lhs: Instant, rhs: Instant) -> Bool {
            lhs.offset < rhs.offset
        }
    }

    private let moved = Mutex(Duration.zero)

    var now: Instant {
        Instant(offset: moved.withLock { $0 })
    }

    var minimumResolution: Duration {
        .zero
    }

    /// Moves the clock on by `duration`.
    func advance(by duration: Duration) {
        moved.withLock { $0 += duration }
    }

    /// Nothing in these tests waits on the clock.
    func sleep(until deadline: Instant, tolerance: Duration?) async throws {
        throw CancellationError()
    }
}
