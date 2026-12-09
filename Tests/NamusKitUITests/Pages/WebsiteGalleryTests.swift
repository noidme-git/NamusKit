#if os(macOS)
import Foundation
import Testing
@testable import NamusKitUI

/// The website's component gallery: what it lists for each sample, how it draws them, and, when the website is being
/// built, the images it writes (see ``WebsiteGallery``).
@MainActor
struct WebsiteGalleryTests {
    @Test("Every sample is listed once, under a file name of its own, a name in words and a level")
    func everySampleListed() {
        let entries = WebsiteGallery.entries()
        #expect(entries.count == ComponentSample.allCases.count)
        #expect(Set(entries.map(\.id)).count == entries.count)
        #expect(entries.allSatisfy { !$0.name.isEmpty && $0.id.allSatisfy { $0.isLetter || $0 == "." } })
        let molecules = entries.filter { $0.level == .molecules }.map(\.id)
        #expect(molecules.contains("base.listRow"))
        #expect(molecules.contains("conversation.qrCode"))
        #expect(entries.first { $0.id == "base.avatar" }?.level == .atoms)
        #expect(entries.contains { $0.id == "control.slider" })
    }

    @Test(
        "A sample's name reads as words",
        arguments: [
            ("avatar", "Avatar"),
            ("iconButtonFloatingDisabled", "Icon button floating disabled"),
            ("qrCode", "QR code")
        ]
    )
    func nameInWords(name: String, words: String) {
        #expect(WebsiteGallery.words(of: name) == words)
    }

    @Test("A sample's alt text is what VoiceOver hears of it, and a sample VoiceOver skips has none")
    func altTextFromAccessibility() throws {
        #expect(WebsiteGallery.spoken(.base(.avatar)) == "Ada Lovelace")
        #expect(WebsiteGallery.spoken(.base(.badgeOverflow)) == "More than 99")
        // 00:53 UTC, wherever the tests run.
        #expect(try #require(WebsiteGallery.spoken(.text(.timestampTime))).contains("12:53"))
        #expect(WebsiteGallery.spoken(.base(.avatarWithoutName)) == nil)
        #expect(WebsiteGallery.spoken(.text(.separator)) == nil)
    }

    @Test("A sample is drawn a phone's width, at twice its points, on the theme's background")
    func drawsAtRetinaScale() throws {
        let view = WebsiteGallery.tile(.base(.badgeCount), family: .solid, appearance: .dark)
        let image = try #require(OffscreenDrawing.image(of: view, scale: WebsiteGallery.scale))
        #expect(image.width == Int(WebsiteGallery.width) * WebsiteGallery.scale)
        let pixels = try #require(Pixels(image))
        let corner = pixels.colour(column: 0, row: 0)
        #expect(corner.alpha == 255, "the background is drawn edge to edge")
    }

    /// Runs only while the website is being built: `Tools/docs/build-site.sh` names the folder.
    @Test(
        "Draws every sample in every built-in theme, light and dark, into the folder the website asks for",
        .enabled(if: WebsiteGallery.requestedOutput != nil, "Only while the website is built")
    )
    func writesTheGallery() throws {
        let folder = try #require(WebsiteGallery.requestedOutput)
        let manifest = try WebsiteGallery.write(to: folder)
        #expect(manifest.images.count == ComponentSample.allCases.count * ThemeFamily.allCases.count * 2)
        for image in manifest.images {
            #expect(FileManager.default.fileExists(atPath: folder.appending(path: image.file).path))
        }
    }
}
#endif
