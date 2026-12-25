import CoreGraphics
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A QR code: drawn with its quiet zone, refused when too long, dark on light in every theme, its tile's corners kept
/// off the code, drawn once for each string with the newest string winning, and what VoiceOver reads.
struct QRCodeImageTests {
    @Test("A string is too long past the 2,331 bytes a code holds, counted in UTF-8, as Core Image draws them")
    func capacity() {
        guard case .modules = QRCodeRendering.draw(String(repeating: "a", count: 2_331)) else {
            Issue.record("the longest string a code holds wasn't drawn")
            return
        }
        #expect(!QRCodeRendering.isTooLong(String(repeating: "a", count: 2_331)))
        #expect(QRCodeRendering.isTooLong(String(repeating: "a", count: 2_332)))
        // Each of these letters is three bytes.
        #expect(QRCodeRendering.isTooLong(String(repeating: "अ", count: 778)))
        #expect(!QRCodeRendering.isTooLong(String(repeating: "अ", count: 777)))
    }

    @Test("A code is square, at one pixel a module, inside a clear quiet zone of at least four modules")
    func modules() throws {
        guard case .modules(let image) = QRCodeRendering.draw("https://example.com/invite/abc123") else {
            Issue.record("the code wasn't drawn")
            return
        }
        #expect(image.width == image.height)
        #expect(image.width >= 21 + 2 * Int(QRCodeRendering.quietZoneModules))
        let pixels = try #require(Pixels(image))
        let zone = Int(QRCodeRendering.quietZoneModules)
        let inner = PixelFrame(left: zone, top: zone, width: image.width - 2 * zone, height: image.height - 2 * zone)
        #expect(pixels.isVisible(inside: inner))
        #expect(!pixels.isVisible(outside: inner))
        // The finder pattern's corner module, the first dark one down the diagonal, is past the quiet zone.
        let corner = (0..<image.width).first { pixels.colour(column: $0, row: $0).alpha == 255 }
        #expect((corner ?? 0) >= zone)
    }

    @Test("A string too long for a code isn't drawn")
    func tooLong() {
        guard case .tooLong = QRCodeRendering.draw(String(repeating: "x", count: 3_000)) else {
            Issue.record("a string too long was drawn")
            return
        }
    }

    /// The test compared the palette with itself: swapping the modules and the tile in `QRCodeColors` still passed.
    @Test("The code is the light appearance's text on its surface in every family, at the contrast the theme reads",
          arguments: Theme.Family.allCases)
    func darkOnLight(family: Theme.Family) {
        let theme = family.theme(brand: Brand(accent: 0x6B4FD8, tintsSurfaces: true))
        for contrast in [ColorSchemeContrast.standard, .increased] {
            let settings = AccessibilityPreferences(contrast: contrast)
            let colors = QRCodeColors(ResolvedTheme(theme: theme, settings: settings))
            let palette = theme.palette(for: Appearance(colorScheme: .light, contrast: contrast))
            #expect(colors.modules == palette.primaryText && colors.tile == palette.surface)
            #expect(colors.modules.relativeLuminance < colors.tile.relativeLuminance)
            let needed: ContrastRequirement = contrast == .increased || family == .highContrast ? .enhancedText : .text
            #expect(needed.isMet(by: colors.modules.contrastRatio(with: colors.tile)), "\(family), \(contrast)")
        }
    }

    @Test("The tile keeps the theme's radius where it can, and rounds less where a corner would reach the code")
    func tileRadius() {
        let sparse = QRCodeTileShape(radius: 18, quietZoneShare: 4.0 / 35)
        #expect(sparse.radius(side: 240) == 18)
        let dense = QRCodeTileShape(radius: 18, quietZoneShare: 4.0 / 187)
        let quietZone = 120 * 4.0 / 187
        #expect(dense.radius(side: 120) < 18)
        #expect(dense.radius(side: 120) * 0.2929 < quietZone, "the corner's cut stays inside the quiet zone")
        #expect(QRCodeTileShape(radius: 18, quietZoneShare: nil).radius(side: 120) == 18)
    }

    /// Clipped to the round theme's 18-point corners, a version-40 code in a 120-point square, whose quiet zone is
    /// under 3 points, lost the corners of all three finder patterns, which scanners look for first.
    ///
    /// Drawn at a phone's two and three pixels to the point. At one, the 187 modules share 120 pixels, so a module
    /// has no middle pixel: drawn at the display's own scale, a runner's one-to-one display blended the corner with
    /// the white around it.
    @Test("A dense code in a small square keeps its finder patterns' corners, in the roundest corners",
          arguments: [2, 3])
    @MainActor
    func denseCodeKeepsItsCorners(scale: Int) throws {
        let outcome = QRCodeRendering.draw(String(repeating: "a", count: 2_331))
        guard case .modules(let image) = outcome else {
            Issue.record("the longest string a code holds wasn't drawn")
            return
        }
        let side = 120
        let theme = Theme(surfaces: .solid, corners: .round)
        let view = QRCodeTile(outcome: outcome)
            .frame(width: CGFloat(side), height: CGFloat(side))
            .theme(theme)
        let drawn = try #require(OffscreenDrawing.image(of: view, scale: scale))
        try #require(drawn.width == side * scale, "drawn \(drawn.width) pixels wide")
        let pixels = try #require(Pixels(drawn))
        let code = try #require(Pixels(image))
        // The top left finder pattern's corner module: the first dark one down the code's diagonal.
        let corner = try #require((0..<image.width).first { code.colour(column: $0, row: $0).alpha == 255 })
        let pixelsPerModule = Double(drawn.width) / Double(image.width)
        let middle = Int((Double(corner) + 0.5) * pixelsPerModule)
        let tile = QRCodeColors(ResolvedTheme(theme: theme, settings: .standard)).tile
        let drawnCorner = pixels.colour(column: middle, row: middle)
        #expect(drawnCorner.alpha == 255, "the finder's corner was clipped away")
        #expect(drawnCorner.colour.contrastRatio(with: tile) > 3, "the finder's corner isn't dark: \(drawnCorner)")
    }

    /// The task drawing a long string was cancelled when the string changed, but Core Image doesn't stop: it then
    /// stored the old string's code over the new one's, which showed nothing, and logged a code no longer shown.
    @Test("A drawing that finishes after its string changed is dropped, and the newest string's code stays")
    @MainActor
    func newestStringWins() async {
        let drawings = HeldDrawings()
        let sink = InMemoryLogSink()
        let drawer = QRCodeDrawer(log: Log(category: "app", sink: sink, minimumLevel: .debug)) {
            await drawings.draw($0)
        }
        let shown = ShownDrawing()
        let first = Task { await drawer.draw("first", into: shown.binding) }
        await drawings.started("first")
        // The app changes the string, as `.task(id:)` cancels the first task and starts one for the new string.
        first.cancel()
        let second = Task { await drawer.draw("second", into: shown.binding) }
        await drawings.started("second")
        await drawings.finish("second", with: .tooLong)
        await second.value
        await drawings.finish("first", with: .failed)
        await first.value
        #expect(shown.drawing?.payload == "second")
        #expect(sink.entries.map { "\($0.level) \($0.message)" } == ["warning tooLong"])
    }

    @Test("A string is drawn and logged once, however often its task runs, and again only when it changes")
    @MainActor
    func drawsEachStringOnce() async {
        let sink = InMemoryLogSink()
        let drawer = QRCodeDrawer(log: Log(category: "app", sink: sink, minimumLevel: .debug)) { _ in .failed }
        let shown = ShownDrawing()
        await drawer.draw("first", into: shown.binding)
        await drawer.draw("first", into: shown.binding)
        #expect(sink.entries.count == 1)
        await drawer.draw("second", into: shown.binding)
        #expect(shown.drawing?.payload == "second")
        #expect(sink.entries.count == 2)
    }

    @Test("VoiceOver reads the app's label as an image, never the code, and says when it couldn't be drawn")
    @MainActor
    func reading() {
        let label = Text(verbatim: "Your code")
        let drawn = QRCodeImage.accessibility(label: label, outcome: nil, isCopyable: true)
        #expect(drawn.label == .words(.given(label)))
        #expect(drawn.element == .ignoringParts)
        #expect(drawn.traits == .isImage)
        #expect(drawn.value == nil)
        for outcome in [QRCodeOutcome.tooLong, .failed] {
            let failed = QRCodeImage.accessibility(label: label, outcome: outcome, isCopyable: true)
            #expect(failed.englishValue == "Couldn't load")
        }
    }

    /// The code was its one artefact, so a pairing or share flow built on it was closed to anyone who couldn't scan it.
    @Test("Whether it's drawn or not, the code offers one action, Copy, which copies what it holds")
    @MainActor
    func copyAction() {
        let label = Text(verbatim: "Your code")
        for outcome in [nil, QRCodeOutcome.tooLong, .failed] {
            let actions = QRCodeImage.accessibility(label: label, outcome: outcome, isCopyable: true).actions
            #expect(actions == [.init(.kit(KitWords.copy), runs: QRCodeAction.copy)])
            #expect(actions.map(\.name.english) == ["Copy"])
        }
        #expect(StringCatalogTests.kitWords.contains("Copy"))
    }

    /// A code that carried a pairing token offered it to the pasteboard whatever the app wanted.
    @Test("An app can turn the Copy action off, for a code whose string people shouldn't paste elsewhere")
    @MainActor
    func copyOff() {
        let label = Text(verbatim: "Your code")
        #expect(EnvironmentValues().qrCodeCopyable)
        #expect(QRCodeImage.accessibility(label: label, outcome: nil, isCopyable: false).actions.isEmpty)
    }

    /// Nothing proved the action copied the code's string: the tests checked only its name and its log line.
    @Test("The Copy action puts what the code holds on the pasteboard, and writes that someone copied it")
    @MainActor
    func copyPerforms() {
        let copied = Copied()
        let pasteboard = Pasteboard { copied.strings.append($0) }
        let sink = InMemoryLogSink()
        let events = QRCodeEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        QRCodeImage.perform(.copy, payload: "https://example.com/i/kq3", pasteboard: pasteboard, events: events)
        #expect(copied.strings == ["https://example.com/i/kq3"])
        #expect(sink.entries.map(\.message) == ["copied"])
    }

    @Test("Copying writes that someone copied the code, at info, never what it holds")
    func copyLogs() {
        let sink = InMemoryLogSink()
        QRCodeEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug)).copied()
        #expect(sink.entries.map(\.level) == [.info])
        #expect(sink.entries.map(\.message) == ["copied"])
    }
}

/// What a test's pasteboard was given.
@MainActor
private final class Copied {
    var strings: [String] = []
}

/// What a code view holds: its latest drawing, as its state does.
@MainActor
private final class ShownDrawing {
    var drawing: QRCodeDrawing?

    /// The drawing, as the view hands its state to the drawer.
    var binding: Binding<QRCodeDrawing?> {
        Binding { self.drawing } set: { self.drawing = $0 }
    }
}

/// Drawings that wait until the test finishes them, as Core Image takes its time, and that don't stop when their task
/// is cancelled, as Core Image doesn't.
private actor HeldDrawings {
    private var held: [String: CheckedContinuation<QRCodeOutcome, Never>] = [:]
    private var awaitingStart: [String: CheckedContinuation<Void, Never>] = [:]

    /// Draws `payload` once the test finishes it.
    func draw(_ payload: String) async -> QRCodeOutcome {
        await withCheckedContinuation { continuation in
            held[payload] = continuation
            awaitingStart.removeValue(forKey: payload)?.resume()
        }
    }

    /// Returns once `payload`'s drawing has started.
    func started(_ payload: String) async {
        guard held[payload] == nil else { return }
        await withCheckedContinuation { awaitingStart[payload] = $0 }
    }

    /// Finishes `payload`'s drawing with `outcome`.
    func finish(_ payload: String, with outcome: QRCodeOutcome) {
        held.removeValue(forKey: payload)?.resume(returning: outcome)
    }
}
