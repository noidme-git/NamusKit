#if os(macOS)
import AppKit
import NamusKitCore
import NamusKitTesting
import NamusKitUI
import SwiftUI
import Testing
@testable import NamusKitApp

/// The app's mark on the start-up screen, drawn as a scene shows the root: on the theme's accent fill while the app
/// starts, and never on the failure screen or over the content.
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

    @Test("While the app starts, its mark is drawn on the accent fill above the ring; without one, the ring alone")
    func markWhileStarting() throws {
        let model = AppModel(modules: [], clock: ManualClock())
        #expect(RootScreen(model) == .progress)
        let marked = try #require(RootDrawing.pixels(Self.root(model, marked: true)))
        let plain = try #require(RootDrawing.pixels(Self.root(model, marked: false)))
        let accent = Theme.solid.palette(for: .light).accent.fill
        // The mark's square is as wide as the large ring, well over 32 points a side, less the words on it.
        #expect(marked.count(of: accent) - plain.count(of: accent) > 1_000)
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
    static func pixels(_ root: AnyView) -> RootPixels? {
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
