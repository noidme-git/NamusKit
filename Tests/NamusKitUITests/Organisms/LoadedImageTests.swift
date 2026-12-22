import NamusKitCore
import NamusKitTesting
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
        clock: ManualClock = ManualClock(),
        log: ComponentLog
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
        let log = ComponentLog()
        let clock = ManualClock()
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
        let log = ComponentLog()
        let phase = await Self.run(Self.reference, loader: FakeImageLoader(.failure), log: log)
        #expect(phase == .failed)
        let failure = log.sink.entries.last
        #expect(failure?.level == .warning)
        #expect(failure?.message == "loadFailed error=FakeLoadFailure.offline")
        #expect(LogCoverageTests.hasEntryShape(failure?.message ?? ""))
    }

    @Test("A cancelled load stays loading and writes no outcome")
    func cancelled() async {
        let log = ComponentLog()
        let phase = await Self.run(Self.reference, loader: FakeImageLoader(.cancelled), log: log)
        #expect(phase == .loading)
        #expect(log.sink.entries.map(\.message).allSatisfy { $0.hasPrefix("loading") })
    }

    /// A URL session's loader throws `URLError(.cancelled)` when its task is cancelled, as when a row scrolls off
    /// screen: once written as a failure, every fast scroll filled the log with false warnings.
    @Test("A load or a preview cancelled with the view's task writes no failure, however the loader reports it")
    func cancelledByURLSession() async {
        let log = ComponentLog()
        let events = LoadedImageEvents(log: log.log)
        let loader = FakeImageLoader(.urlCancelled)
        let load = Task { @MainActor in
            await LoadedImageLook.load(
                Self.reference,
                loader: loader,
                pixelSize: Self.size,
                stopwatch: Stopwatch(ManualClock()),
                events: events
            )
        }
        load.cancel()
        #expect(await load.value == .loading)
        let preview = Task { @MainActor in
            await LoadedImageLook.preview(Self.reference, loader: loader, pixelSize: Self.size, events: events)
        }
        preview.cancel()
        #expect(await preview.value == nil)
        #expect(log.written.allSatisfy { $0.level == .debug && $0.message.hasPrefix("loading") }, "\(log.written)")
    }

    @Test("Once loaded, a new size keeps the image until the sharper one loads; a new image or attempt loads afresh")
    func resizeKeepsImage() {
        let image = Image(systemName: "photo")
        let sharper = Image(systemName: "photo.fill")
        let first = LoadedImageRequest(referenceID: "a", previewID: nil, attempt: 0, pixelSize: Self.size)
        let resized = LoadedImageRequest(
            referenceID: "a",
            previewID: nil,
            attempt: 0,
            pixelSize: CGSize(width: 288, height: 384)
        )
        let other = LoadedImageRequest(referenceID: "b", previewID: nil, attempt: 0, pixelSize: Self.size)
        let retried = LoadedImageRequest(referenceID: "a", previewID: nil, attempt: 1, pixelSize: Self.size)
        #expect(LoadedImagePhase.starting(.loaded(image), request: resized, after: first) == .loaded(image))
        #expect(LoadedImagePhase.starting(.loaded(image), request: other, after: first) == .loading)
        #expect(LoadedImagePhase.starting(.loaded(image), request: retried, after: first) == .loading)
        #expect(LoadedImagePhase.starting(.failed, request: resized, after: first) == .loading)
        #expect(LoadedImagePhase.starting(.loaded(image), request: first, after: nil) == .loading)
        // The sharper image swaps in once it's there; where it fails, the one showing stays.
        #expect(LoadedImagePhase.finished(.loaded(sharper), showing: .loaded(image)) == .loaded(sharper))
        #expect(LoadedImagePhase.finished(.failed, showing: .loaded(image)) == .loaded(image))
        #expect(LoadedImagePhase.finished(.failed, showing: .loading) == .failed)
    }

    /// The preview once drew its own blur and a bare lock straight over the photo, with nothing under the lock to
    /// keep it readable on a light or busy preview.
    @Test(
        "A hidden image's preview is hidden through concealed: VoiceOver hears Hidden, not the preview, in all themes",
        arguments: Theme.Family.allCases
    )
    func concealedPreview(family: Theme.Family) {
        let preview = LoadedImageConcealedPreview(
            image: Image(systemName: "person.crop.square.fill"),
            size: CGSize(width: 120, height: 160),
            contentMode: .fill
        )
        let applied = AppliedAccessibilityReading.values(in: preview, theme: family.theme)
        #expect(applied.contains(ConcealedLook.coverAccessibility(label: Text(ConcealedLook.hidden))), "\(family)")
        #expect(applied.contains(ConcealedLook.contentAccessibility(isConcealed: true)), "\(family)")
        let words = applied.map(AccessibilityWords.init)
        #expect(words.contains { $0.label == "Hidden" }, "\(family)")
    }

    @Test("Without a reference it's concealed and loads nothing; without a loader it falls back, at notice")
    func withoutReferenceOrLoader() async {
        let concealedLog = ComponentLog()
        let loader = FakeImageLoader(.image)
        #expect(await Self.run(nil, loader: loader, log: concealedLog) == .concealed)
        #expect(concealedLog.sink.entries.isEmpty)
        #expect(loader.pixelSizes.isEmpty)
        let fallbackLog = ComponentLog()
        #expect(await Self.run(Self.reference, loader: nil, log: fallbackLog) == .empty)
        #expect(fallbackLog.written == [LogCoverageTests.Written(.notice, "fallback reason=noLoader")])
    }

    @Test("A preview that fails writes so at debug and shows nothing; a cancelled one writes nothing")
    func preview() async {
        let log = ComponentLog()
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
        let loaded = KeptImage(id: "first", image: Image(systemName: "photo"))
        #expect(KeptImage.kept(loaded, for: ImageReference(id: "first"))?.id == "first")
        #expect(KeptImage.kept(loaded, for: ImageReference(id: "second")) == nil, "never another image's preview")
        #expect(KeptImage.kept(loaded, for: nil) == nil)
        #expect(KeptImage.kept(nil, for: ImageReference(id: "first")) == nil)
    }

    @Test("What shows: concealed without a reference, the placeholder without a loader, else the load's phase")
    func shown() {
        let image = Self.reference
        let request = LoadedImageRequest(referenceID: image.id, previewID: nil, attempt: 0, pixelSize: Self.size)
        #expect(LoadedImagePhase.shown(.failed, reachedFor: request, reference: nil, hasLoader: true) == .concealed)
        #expect(LoadedImagePhase.shown(.failed, reachedFor: request, reference: image, hasLoader: false) == .empty)
        #expect(LoadedImagePhase.shown(.failed, reachedFor: request, reference: image, hasLoader: true) == .failed)
        #expect(LoadedImagePhase.shown(.loading, reachedFor: request, reference: image, hasLoader: true) == .loading)
    }

    @Test("A retry writes the tap at info and asks for a new load; a new size or attempt is a new request")
    func retry() {
        let log = ComponentLog()
        let attempt = HeldValue(0)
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

    @Test("Inside a control, a failed image is the placeholder alone, read as the image, with no retry of its own")
    func failedInsideControl() {
        let label = Text(verbatim: "Navy check")
        let placeholder = AppliedAccessibilityReading.values(
            in: LoadedImageFailed(failure: .placeholder, label: label) {}
        )
        #expect(placeholder.contains(ImagePlaceholder.Reason.failed.accessibility(label: label)))
        #expect(!placeholder.contains(LoadedImageLook.retryAccessibility), "no button of its own to try again")
        let alone = AppliedAccessibilityReading.values(in: LoadedImageFailed(failure: .retry, label: label) {})
        #expect(alone.contains(LoadedImageLook.retryAccessibility), "on its own, it offers to try again")
    }

    @Test(
        "Concealed, without a loader and failed, it draws inside its frame in both directions, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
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
            try ComponentDirection.expectDraws(view, width: 72, height: 96, family: family, direction: direction)
        }
    }

    @Test("It clips to the theme's card shape, or to a rectangle where its tokens say so or a view draws it whole")
    func clipShape() {
        let theme = ResolvedTheme(theme: .elevated, settings: .standard)
        #expect(LoadedImageLook.clipShape(LoadedImageTokens(), in: theme) == theme.corners.shape(for: .card))
        #expect(LoadedImageLook.clipShape(LoadedImageTokens(isClipped: false), in: theme) == .rectangle)
        #expect(LoadedImageLook.clipShape(LoadedImageTokens(), clip: .frame, in: theme) == .rectangle)
        #expect(LoadedImageLook.clipShape(LoadedImageTokens(isClipped: true), clip: .frame, in: theme) == .rectangle)
    }

    @Test("Its placeholders stay inside its frame at the largest text size", arguments: ScriptRenderingTests.textSizes)
    func largestText(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(LoadedImage(nil).frame(height: 96), textSize: textSize, width: 72)
        try ComponentScripts.expectInside(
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
        /// Cancelled as a URL session reports it.
        case urlCancelled
    }

    private let outcome: Outcome
    private let clock: ManualClock
    private let takes: Duration
    private let asked = Mutex<[CGSize]>([])

    init(_ outcome: Outcome, clock: ManualClock = ManualClock(), takes: Duration = .zero) {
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
        case .urlCancelled: throw URLError(.cancelled)
        }
    }
}
