import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A loaded image whose reference changes while the view keeps its identity, as a reused row's or a pager's page's:
/// what shows is the phase of the image shown, never the last one's.
extension LoadedImageTests {
    /// Drawn end to end: a row reused for another image. Here the image's task restarts within the update that brings
    /// the new reference, so this passed before the phase was bound to its reference too; the rule below is what holds
    /// it where the view updates before its task restarts, as one that comes back on screen.
    @Test("A new reference shows loading, never the last image, until its own image is there")
    func newReferenceDropsTheLastImage() async throws {
        let first = ImageReference(id: "person-1-photo", accessibilityLabel: Text(verbatim: "First photo"))
        let second = ImageReference(id: "person-2-photo", accessibilityLabel: Text(verbatim: "Second photo"))
        let gate = LoadGate()
        let loader = HeldImageLoader(holding: second.id, until: gate)
        let applied = AppliedValues()
        func image(_ reference: ImageReference) -> some View {
            LoadedImage(reference)
                .frame(width: Self.size.width, height: Self.size.height)
                .imageLoader(loader)
                .theme(.solid)
                .overlayPreferenceValue(AppliedAccessibility.self) { values -> Color in
                    applied.record(values)
                    return Color.clear
                }
        }
        let firstShown = LoadedImageLook.imageAccessibility(label: first.accessibilityLabel)
        let secondShown = LoadedImageLook.imageAccessibility(label: second.accessibilityLabel)
        let loading = try #require(SkeletonAccessibility(isLoading: true).loading)
        let renderer = ImageRenderer(content: image(first))
        // The load runs in the image's task, which a yield lets finish; the next drawing shows it.
        for _ in 0..<20 where !applied.values.contains(firstShown) {
            await Task.yield()
            _ = renderer.cgImage
        }
        try #require(applied.values.contains(firstShown), "the first image loaded")
        // The row is reused for the second image, whose load waits: no update, not even the first, before its load
        // starts, reads the first image as the second.
        let reused = applied.drawings.count
        renderer.content = image(second)
        _ = renderer.cgImage
        await settle()
        _ = renderer.cgImage
        try #require(gate.started == 1, "the second image is loading")
        let sinceReused = applied.drawings.dropFirst(reused)
        #expect(!sinceReused.contains { $0.contains(secondShown) }, "the first image, read as the second's")
        #expect(applied.values.contains(loading))
        gate.open()
        for _ in 0..<20 where !applied.values.contains(secondShown) {
            await Task.yield()
            _ = renderer.cgImage
        }
        #expect(applied.values.contains(secondShown), "its own image, once it's there")
    }

    /// The phase was the view's alone, not its image's: for the update before the next load started, a view that kept
    /// its identity as its reference changed, such as a reused row, drew the last image, its failure or its lock, read
    /// by the new image's label, and told the control around it the last image's stage.
    @Test("A phase reached for another image, or before any load, shows as loading; a new size keeps the image")
    func shownForItsOwnReference() {
        let reference = Self.reference
        let image = LoadedImagePhase.loaded(Image(systemName: "photo"))
        func request(_ id: String?, size: CGSize = Self.size) -> LoadedImageRequest {
            LoadedImageRequest(referenceID: id, previewID: nil, attempt: 0, pixelSize: size)
        }
        let other = request("person-7-photo")
        #expect(LoadedImagePhase.shown(image, reachedFor: other, reference: reference, hasLoader: true) == .loading)
        #expect(LoadedImagePhase.shown(.failed, reachedFor: other, reference: reference, hasLoader: true) == .loading)
        #expect(LoadedImagePhase.shown(.concealed, reachedFor: request(nil), reference: reference, hasLoader: true)
            == .loading, "never the last image's lock")
        #expect(LoadedImagePhase.shown(.loading, reachedFor: nil, reference: reference, hasLoader: true) == .loading)
        #expect(LoadedImagePhase.shown(.loading, reachedFor: nil, reference: nil, hasLoader: true) == .concealed)
        let resized = request(reference.id, size: CGSize(width: 288, height: 384))
        #expect(LoadedImagePhase.shown(image, reachedFor: resized, reference: reference, hasLoader: true) == image)
    }
}

/// A loader that hands back a symbol at once, but holds the load of one image until its gate opens.
final class HeldImageLoader: ImageLoader {
    private let held: String
    private let gate: LoadGate

    /// Holds the load of the image whose identifier is `held` until `gate` opens.
    init(holding held: String, until gate: LoadGate) {
        self.held = held
        self.gate = gate
    }

    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        if reference.id == held {
            await gate.load()
        }
        return Image(systemName: "photo")
    }
}

/// What each drawing applied for VoiceOver, as a test reads it after each one: the last, and every one in turn.
final class AppliedValues {
    /// What every drawing applied, in turn, each update within one drawing too.
    private(set) var drawings: [[ViewAccessibility]] = []

    /// What the last drawing applied.
    var values: [ViewAccessibility] {
        drawings.last ?? []
    }

    /// Records what a drawing applied.
    func record(_ values: [ViewAccessibility]) {
        drawings.append(values)
    }
}
