import CoreGraphics
import SwiftUI
import Testing
@testable import NamusKitUI

/// Every public component, drawn off screen in each built-in theme, light and dark: a check that each one draws
/// something, at a size, in every theme. What each draws is covered by the tests of its logic; this proves none comes
/// out empty, or at zero size, in any theme.
@MainActor
struct ComponentRenderingTests {
    @Test(
        "Every component renders in every theme, light and dark",
        arguments: ThemeFamily.allCases, [ColorScheme.light, .dark]
    )
    func rendersEveryComponent(family: ThemeFamily, colorScheme: ColorScheme) throws {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for sample in ComponentSample.allCases {
            let renderer = ImageRenderer(
                content: ComponentSampleView(sample: sample)
                    .theme(theme)
                    .environment(\.colorScheme, colorScheme)
            )
            renderer.proposedSize = ProposedViewSize(width: 360, height: nil)
            let image = try #require(renderer.cgImage, "\(sample) didn't render")
            #expect(image.width > 0 && image.height > 0, "\(sample) rendered at zero size")
            #expect(Self.hasVisiblePixels(image), "\(sample) rendered empty")
        }
    }

    @Test("The whole gallery renders in every theme", arguments: ThemeFamily.allCases)
    func rendersTheGallery(family: ThemeFamily) throws {
        let renderer = ImageRenderer(content: ComponentGallery().theme(family.theme))
        renderer.proposedSize = ProposedViewSize(width: 390, height: 2_000)
        let image = try #require(renderer.cgImage)
        #expect(Self.hasVisiblePixels(image))
    }

    /// Whether any pixel of `image` is not fully transparent.
    static func hasVisiblePixels(_ image: CGImage) -> Bool {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return false }
        var pixels = [UInt8](repeating: 0, count: width * height * 4)
        let drawn = pixels.withUnsafeMutableBytes { buffer -> Bool in
            guard let context = CGContext(
                data: buffer.baseAddress,
                width: width,
                height: height,
                bitsPerComponent: 8,
                bytesPerRow: width * 4,
                space: CGColorSpaceCreateDeviceRGB(),
                bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue
            ) else { return false }
            context.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
            return true
        }
        return drawn && stride(from: 3, to: pixels.count, by: 4).contains { pixels[$0] > 0 }
    }
}
