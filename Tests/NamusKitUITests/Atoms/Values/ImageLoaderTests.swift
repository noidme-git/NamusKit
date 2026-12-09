import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

/// The image seam: references, and the loader the environment hands down. The environment tests render a small view
/// tree once, off screen, with a probe that keeps the loader it was given.
@MainActor
struct ImageLoaderTests {
    @Test("References are equal when both their identifiers and labels are")
    func referenceEquality() {
        let front = ImageReference(id: "shirt-1", accessibilityLabel: Text("Front"))
        #expect(front == ImageReference(id: "shirt-1", accessibilityLabel: Text("Front")))
        #expect(front != ImageReference(id: "shirt-1", accessibilityLabel: Text("Back")))
        #expect(front != ImageReference(id: "shirt-1"))
        #expect(front != ImageReference(id: "shirt-2", accessibilityLabel: Text("Front")))
    }

    @Test("A reference hashes by its identifier, so a new label is the same image in a set")
    func referenceHashing() {
        let front = ImageReference(id: "shirt-1", accessibilityLabel: Text("Front"))
        let relabelled = ImageReference(id: "shirt-1", accessibilityLabel: Text("Back"))
        #expect(front.hashValue == relabelled.hashValue)
        #expect(Set([front, front]).count == 1)
        #expect(Set([front, ImageReference(id: "shirt-2")]).count == 2)
    }

    @Test("Without a loader, the environment has none")
    func noLoaderByDefault() {
        #expect(EnvironmentValues().imageLoader == nil)
        let probe = LoaderProbe()
        render(LoaderProbeView(probe: probe))
        #expect(probe.wasRendered)
        #expect(probe.loader == nil)
    }

    @Test("A view gets the loader handed down above it")
    func handsDown() {
        let loader = StubImageLoader()
        let probe = LoaderProbe()
        render(LoaderProbeView(probe: probe).imageLoader(loader))
        #expect(probe.loader === loader)
    }

    @Test("The nearest loader wins, and only below it")
    func nearestWins() {
        let outer = StubImageLoader()
        let inner = StubImageLoader()
        let outside = LoaderProbe()
        let inside = LoaderProbe()
        render(
            VStack {
                LoaderProbeView(probe: outside)
                LoaderProbeView(probe: inside).imageLoader(inner)
            }
            .imageLoader(outer)
        )
        #expect(outside.loader === outer)
        #expect(inside.loader === inner)
    }

    private func render(_ view: some View) {
        let renderer = ImageRenderer(content: view)
        _ = renderer.cgImage
    }
}

/// A loader that hands back the same symbol for every reference.
private final class StubImageLoader: ImageLoader {
    func image(for reference: ImageReference, pixelSize: CGSize) async throws -> Image {
        Image(systemName: "photo")
    }
}

/// What a probe view was given.
@MainActor
private final class LoaderProbe {
    var wasRendered = false
    var loader: (any ImageLoader)?
}

private struct LoaderProbeView: View {
    let probe: LoaderProbe

    @Environment(\.imageLoader) private var loader

    var body: some View {
        Text(verbatim: record())
    }

    /// Records what the view was given, and returns its text.
    private func record() -> String {
        probe.wasRendered = true
        probe.loader = loader
        return "Probe"
    }
}
