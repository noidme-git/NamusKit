#if os(macOS)
import AppKit
import NamusKitCore
import NamusKitTesting
import SwiftUI
import Testing
@testable import NamusKitApp
@testable import NamusKitUI

/// The app's mark on the start-up screen, drawn as a scene shows the root: large, on the brand's colour edge to edge
/// while the app starts, skipped by VoiceOver, and never on the failure screen or over the content.
@MainActor
struct AppRootBrandTests {
    /// The root over `model`, in the solid theme, with the tests' mark or without one.
    private static func root(_ model: AppModel, marked: Bool) -> AnyView {
        if marked {
            AnyView(AppRoot(model: model, theme: .solid) { Color.clear } brand: { Text(verbatim: "Mark") })
        } else {
            AnyView(AppRoot(model: model, theme: .solid) { Color.clear })
        }
    }

    /// The mark sat in a square as wide as the ring, about 40 points of art, on a screen of the theme's background:
    /// too small for an event's art to read.
    @Test("While the app starts, its mark is drawn large on the accent's fill edge to edge; without it, the ring alone")
    func markWhileStarting() throws {
        let model = AppModel(modules: [], clock: ManualClock())
        #expect(RootScreen(model) == .progress)
        // Art that fills the room it's given, as a picture scaled to fit fills it on one side.
        let marked = try #require(RootDrawing.pixels(AppRoot(model: model, theme: .solid) { Color.clear } brand: {
            Rectangle()
        }))
        let plain = try #require(RootDrawing.pixels(Self.root(model, marked: false)))
        let accent = Theme.solid.palette(for: .light).accent
        let fill = marked.share(of: accent.fill)
        let mark = marked.share(of: accent.onFill)
        #expect(fill > 0.3, "the brand's colour round the mark: \(fill) of the screen")
        #expect(fill + mark > 0.9, "edge to edge, round the mark, the ring and its words")
        // The colour on the fill is the theme's background's in light, so it counts as the mark only on the fill.
        #expect(mark > 0.25, "the mark large, in the colour that reads on the fill: \(mark) of the screen")
        #expect(plain.share(of: accent.fill) < 0.01, "without a mark, the theme's background")
    }

    /// The mark was hidden by a modifier of its own, outside the kit's seam, so a mark VoiceOver read failed nothing.
    @Test("VoiceOver skips the mark: the start-up screen hides it through the kit's accessibility, and nothing more")
    func markSkippedByVoiceOver() {
        let model = AppModel(modules: [], clock: ManualClock())
        let marked = RootAccessibility.applied(in: Self.root(model, marked: true))
        let plain = RootAccessibility.applied(in: Self.root(model, marked: false))
        #expect(!plain.isEmpty, "the ring's own element")
        #expect(marked.count { $0 == .hidden } == plain.count { $0 == .hidden } + 1)
        #expect(marked.count == plain.count + 1)
    }

    @Test("The failure screen and the content draw the same with a mark as without one")
    func markOnlyWhileStarting() async throws {
        let failing = AppModel(
            modules: [TestModule(id: "a", journal: Journal(), body: { _ in throw TestFailure.refused })],
            requiredModules: ["a"],
            clock: ManualClock()
        )
        await failing.start()
        #expect(RootScreen(failing) == .failure(canRetry: true))
        let running = AppModel(modules: [], clock: ManualClock())
        await running.start()
        #expect(RootScreen(running) == .content)
        for model in [failing, running] {
            let marked = try #require(RootDrawing.pixels(Self.root(model, marked: true)))
            let plain = try #require(RootDrawing.pixels(Self.root(model, marked: false)))
            #expect(marked == plain, "\(RootScreen(model).name)")
        }
    }
}

/// The root as a phone's screen draws it, in the light appearance, through a hosting view's display cache, as the
/// kit's drawn tests draw, tagged sRGB so every colour comes back as the theme gives it. What the root starts never
/// runs, as the run loop doesn't turn while a test draws.
@MainActor
private enum RootDrawing {
    /// The pixels of `root`, drawn a phone's size; nil where it can't be drawn.
    static func pixels(_ root: some View) -> RootPixels? {
        let host = NSHostingView(rootView: AnyView(root.environment(\.colorScheme, .light)))
        host.appearance = NSAppearance(named: .aqua)
        host.frame = CGRect(x: 0, y: 0, width: 390, height: 640)
        host.layoutSubtreeIfNeeded()
        guard let cache = host.bitmapImageRepForCachingDisplay(in: host.bounds)?.retagging(with: .sRGB) else {
            return nil
        }
        host.cacheDisplay(in: host.bounds, to: cache)
        return cache.cgImage.flatMap(RootPixels.init)
    }
}

/// What the root's views apply through NamusKitUI's accessibility seam, read off the root as a scene draws it.
@MainActor
private enum RootAccessibility {
    /// Every value `root`'s views applied, inner views first.
    static func applied(in root: some View) -> [ViewAccessibility] {
        let recording = Recording()
        _ = RootDrawing.pixels(root.overlayPreferenceValue(AppliedAccessibility.self) { values -> Color in
            recording.values = values
            return Color.clear
        })
        return recording.values
    }

    /// Where the drawing leaves the values it read.
    private final class Recording {
        var values: [ViewAccessibility] = []
    }
}

/// The pixels of a drawing in sRGB, eight bits a channel; equal where every pixel is.
private struct RootPixels: Equatable {
    private let bytes: [UInt8]

    /// The pixels of `image`, or nil where it can't be read.
    init?(_ image: CGImage) {
        let width = image.width
        let height = image.height
        var bytes = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = bytes.withUnsafeMutableBytes { buffer -> Bool in
            guard let space = CGColorSpace(name: CGColorSpace.sRGB), let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: space,
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        guard drawn else { return nil }
        self.bytes = bytes
    }

    /// The share of the drawing's pixels that are opaque and `color`, as ``count(of:)`` counts them.
    func share(of color: SRGBColor) -> Double {
        Double(count(of: color)) / Double(max(bytes.count / 4, 1))
    }

    /// How many opaque pixels are `color`, within a step of rounding in each channel.
    func count(of color: SRGBColor) -> Int {
        let wanted = [Int(color.red), Int(color.green), Int(color.blue)]
        var count = 0
        for index in stride(from: 0, to: bytes.count, by: 4) where bytes[index + 3] == 255 {
            let channels = (0..<3).map { Int(bytes[index + $0]) }
            if zip(channels, wanted).allSatisfy({ abs($0 - $1) <= 2 }) {
                count += 1
            }
        }
        return count
    }
}
#endif
