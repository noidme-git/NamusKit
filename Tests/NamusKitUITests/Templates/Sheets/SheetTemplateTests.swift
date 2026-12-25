import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The sheet template and the chrome it shares with a footnote's sheet: the detents it offers and opens at, its title
/// read first as a heading, Close and the escape gesture, what it writes as it shows and closes, and its title and
/// Close in both directions and at the largest text sizes.
@MainActor
struct SheetTemplateTests {
    @Test("A sheet offers the app's detents in its order; the large one alone at accessibility sizes, or with none")
    func detents() {
        func offered(_ detents: [SheetDetent], stacksContent: Bool = false) -> [PresentationDetent] {
            SheetChromeLook.presentationDetents(detents, fittedHeight: nil, stacksContent: stacksContent)
        }
        #expect(offered([.medium, .large]) == [.medium, .large])
        #expect(offered([.large, .medium]) == [.large, .medium])
        #expect(offered([.medium, .large], stacksContent: true) == [.large])
        #expect(offered([]) == [.large])
    }

    @Test("A fitted sheet is the medium height until it's measured, then as tall as its content and what's around it")
    func fittedDetent() {
        typealias Look = SheetChromeLook
        #expect(Look.presentationDetents([.fitted], fittedHeight: nil, stacksContent: false) == [.medium])
        #expect(Look.presentationDetents([.fitted, .large], fittedHeight: 320, stacksContent: false) == [
            .height(320), .large
        ])
        // The sheet, less the room its scrolling content is given, plus the content's own height, rounded up.
        #expect(Look.fittedHeight(sheet: 400, scroll: 300, content: 120.5) == 221)
        #expect(Look.fittedHeight(sheet: 400, scroll: 300, content: 0) == nil, "not measured yet")
        #expect(Look.fittedHeight(sheet: 0, scroll: 0, content: 120) == nil)
    }

    @Test("A sheet opens at the app's first detent, at the large one at accessibility sizes, and keeps the one chosen")
    func openingAndChosenDetent() {
        typealias Look = SheetChromeLook
        #expect(Look.openingDetent([.large, .medium], stacksContent: false) == .large)
        #expect(Look.openingDetent([.fitted, .large], stacksContent: false) == .fitted)
        #expect(Look.openingDetent([.medium, .large], stacksContent: true) == .large)
        #expect(Look.openingDetent([], stacksContent: false) == .large)
        #expect(Look.chosen(nil, in: [.medium, .large]) == .medium)
        // Chosen by its place, so a fitted detent the sheet measures stays chosen as its height changes.
        #expect(Look.chosen(0, in: [.height(320), .large]) == .height(320))
        #expect(Look.chosen(1, in: [.large]) == .large, "at accessibility sizes, the one there is")
    }

    @Test("Its title is a heading, at the leading edge so VoiceOver reads it first; Close takes taps over the minimum")
    func titleAndClose() {
        let applied = AppliedAccessibilityReading.values(in: Self.sheet())
        #expect(applied.contains(SheetChromeLook.titleAccessibility))
        #expect(applied.contains(SheetChromeLook.closeAccessibility))
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains(SheetChromeLook.accessibility), "a container whose escape closes it")
        #expect(String(localized: KitWords.close) == "Close")
    }

    @Test(
        "The title leads and Close trails: the title on the left left to right, on the right right to left",
        arguments: ComponentDirection.directions
    )
    func titleLeads(direction: LayoutDirection) throws {
        let sheet = SheetTemplate(ComponentDirection.probe(ComponentDirection.red)) {
            Text(verbatim: "Content")
        }
        .frame(width: 358, height: 400)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: sheet,
            family: .solid,
            direction: direction
        )
    }

    /// With no bar, the sheet kept an empty inset at its foot, and under its padding its scrolling content drew
    /// nothing, where there's no safe area at the foot.
    @Test("Its content draws, with a bar under it or with none")
    func contentDraws() throws {
        let red = SRGBColor(red: 255, green: 0, blue: 0)
        func reds(_ sheet: some View) throws -> Int {
            let image = OffscreenDrawing.image(of: sheet.frame(width: 320, height: 480), scale: 2)
            let pixels = try #require(image.flatMap { Pixels($0) })
            return pixels.count(of: red, inColumns: 0..<pixels.width)
        }
        let content = Color(red).frame(width: 100, height: 40)
        #expect(try reds(SheetTemplate("Delivery") { content }) > 0, "with no bar")
        #expect(try reds(SheetTemplate("Delivery") { content } bar: { Text(verbatim: "Bar") }) > 0, "with a bar")
    }

    /// At the largest size a long Telugu title grew the header past the sheet's top and bottom on a narrow phone.
    @Test("At accessibility text sizes the header scrolls with the content: a title taller than the sheet stays in it")
    func headerScrollsAtAccessibilitySizes() throws {
        let title = Array(repeating: "Delivery", count: 300).joined(separator: " ")
        try ComponentScripts.expectInside(
            SheetTemplate(title) { Text(verbatim: "Standard") }.frame(height: 480),
            textSize: .accessibility1,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("Its title and Close keep inside the sheet at the largest text sizes, on a narrow phone, in every script")
    func titleAtLargeSizes() throws {
        for sample in ScriptSample.all {
            for textSize in ScriptRenderingTests.textSizes {
                try ComponentScripts.expectInside(
                    SheetTemplate(sample.title) { Text(verbatim: sample.label) }.frame(height: 480),
                    textSize: textSize,
                    width: ComponentScripts.narrowWidth,
                    "\(sample.name) \(textSize)"
                )
            }
        }
    }

    @Test(
        "As it shows, it's written at notice with the detent it opens at; as it goes, at info with how it closed",
        arguments: SheetCloseSource.allCases
    )
    func presentedAndClosed(source: SheetCloseSource) async throws {
        let log = ComponentLog()
        let place = SheetPlace()
        let drawn = DrawnAccessibility(SheetPlaceView(place: place).log(log.log))
        switch source {
        case .closeButton: try drawn.activate { $0 == SheetChromeLook.closeAccessibility }
        case .escape: try drawn.escape()
        case .elsewhere: break
        }
        // The sheet goes, as it does once it's closed, swiped down or closed by the app: drawn again once the change
        // has reached the view.
        place.isShown = false
        await settle(drawn) { log.written.count >= 2 }
        #expect(log.written == [
            Written(.notice, "presented detent=medium"),
            Written(.info, "closed source=\(source)")
        ])
    }

    @Test("At accessibility text sizes it opens at the large detent, and says so")
    func presentedLargeAtAccessibilitySizes() {
        let log = ComponentLog()
        let stage = Stage(Self.sheet().environment(\.dynamicTypeSize, .accessibility3).log(log.log))
        #expect(log.written == [Written(.notice, "presented detent=large")])
        withExtendedLifetime(stage) {}
    }

    @Test("A footnote's sheet is the same chrome: no title, Done for Close, its own entries as it shows and goes")
    func footnoteSheet() {
        let log = ComponentLog()
        func sheet(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                FootnoteSheet(explanation: Text(verbatim: "The whole story"))
            }
            .log(log.log)
        }
        let applied = AppliedAccessibilityReading.values(in: FootnoteSheet(explanation: Text(verbatim: "All of it")))
        #expect(applied.contains(SheetChromeLook.accessibility))
        #expect(!applied.contains(SheetChromeLook.titleAccessibility), "no title")
        let stage = Stage(sheet(isShown: true))
        stage.show(sheet(isShown: false))
        #expect(log.written == [
            Written(.notice, "sheetShown"),
            Written(.notice, "sheetDismissed")
        ])
    }

    /// The paged feed stood its pinned sheet at detents of its own beside the sheet template, which owns how the kit's
    /// sheets stand, look and close. Read from the sources, since the Mac presents no sheet off screen.
    @Test("No template sets a sheet's detents: the sheet template sets them")
    func templatesSetNoDetents() throws {
        let templates = try KitSources.files(withExtension: "swift").filter { $0.path.hasPrefix("Templates/") }
        let standing = templates.filter { KitSources.code(of: $0.text).contains(".presentationDetents(") }
        #expect(standing.map(\.path) == [])
    }

    /// A sheet of the app's, with a title, a line of content and a bar, a phone's size.
    static func sheet(detents: [SheetDetent] = [.medium, .large]) -> some View {
        SheetTemplate("Delivery options", detents: detents) {
            Text(verbatim: "Arrives Thursday")
        } bar: {
            ActionBar(primary: BarAction(Text(verbatim: "Choose")) {})
        }
        .frame(width: 358, height: 480)
    }
}

/// Whether a test's sheet still shows, as the app's state holds it while the sheet is presented.
@MainActor
@Observable
final class SheetPlace {
    /// Whether the sheet shows.
    var isShown = true
}

/// A test's sheet while its place says it shows: what goes once it's closed.
struct SheetPlaceView: View {
    let place: SheetPlace

    var body: some View {
        if place.isShown {
            SheetTemplateTests.sheet()
        }
    }
}
