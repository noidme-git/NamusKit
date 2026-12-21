import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The overlay over a camera's view while the app scans: where to aim, frames around what the app found, the one
/// chosen, the app's hint and Try Again.
@MainActor
struct ScanOverlayTests {
    typealias Written = LogCoverageTests.Written
    typealias Placement = ScanOverlayLook.Placement

    /// An overlay 300 points wide and 400 tall: its aim frame is 180 points square in the middle.
    static let size = CGSize(width: 300, height: 400)

    /// Two codes the app found: one near the top left, one lower down on the right.
    static let codes = [
        ScanOverlay.Found(
            id: "first",
            area: CGRect(x: 0.125, y: 0.125, width: 0.25, height: 0.25),
            name: Text(verbatim: "QR code")
        ),
        ScanOverlay.Found(
            id: "second",
            area: CGRect(x: 0.5, y: 0.375, width: 0.375, height: 0.25),
            name: Text(verbatim: "Barcode")
        )
    ]

    /// The overlay in `phase`, 300 by 400 points.
    static func overlay(
        _ phase: ScanOverlay.Phase,
        found: [ScanOverlay.Found] = codes,
        selection: Binding<String?> = .constant(nil),
        hint: Text = Text(verbatim: "Point at a code"),
        onRetry: (() -> Void)? = nil
    ) -> some View {
        ScanOverlay(phase: phase, found: found, selection: selection, hint: hint, onRetry: onRetry)
            .frame(width: size.width, height: size.height)
    }

    /// Whether `one` and `other` are the same rectangle, to a thousandth of a point.
    static func isClose(_ one: CGRect, _ other: CGRect) -> Bool {
        [one.minX - other.minX, one.minY - other.minY, one.width - other.width, one.height - other.height]
            .allSatisfy { abs($0) < 0.001 }
    }

    // MARK: - Where the frames go

    /// The metrics with the theme's own tokens.
    static let standard = ScanOverlayMetrics(ScanOverlayTokens())

    @Test("The aim frame is a square in the middle, three fifths of the overlay's shorter side")
    func aimArea() {
        #expect(Self.isClose(Self.standard.aimArea(in: Self.size), CGRect(x: 60, y: 110, width: 180, height: 180)))
        let wide = Self.standard.aimArea(in: CGSize(width: 400, height: 300))
        #expect(Self.isClose(wide, CGRect(x: 110, y: 60, width: 180, height: 180)))
        #expect(Self.standard.aimArea(in: .zero).isEmpty)
    }

    @Test("The theme's tokens size the aim frame: a share of the shorter side above 0 and at most 1, else three fifths")
    func aimTokens() {
        let wide = ScanOverlayMetrics(ScanOverlayTokens(aimShare: 0.9))
        #expect(Self.isClose(wide.aimArea(in: Self.size), CGRect(x: 15, y: 65, width: 270, height: 270)))
        #expect(ScanOverlayMetrics(ScanOverlayTokens(aimShare: 1.5)).aimShare == 1, "never past the overlay")
        #expect(ScanOverlayMetrics(ScanOverlayTokens(aimShare: 0)).aimShare == 0.6, "a frame of nothing aims nowhere")
        #expect(ScanOverlayMetrics(ScanOverlayTokens(aimShare: -1)).aimShare == 0.6)
        #expect(ScanOverlayMetrics(ScanOverlayTokens(aimShare: .nan)).aimShare == 0.6)
    }

    @Test("What the app found can be made on another actor, such as its detection's, and handed to the overlay")
    func foundIsSendable() async {
        let found = Self.codes[1]
        let handedBack = await Task.detached { found }.value
        #expect(handedBack == found)
        #expect(handedBack != Self.codes[0])
    }

    @Test("A found area, a share of the overlay from its top-left corner, is placed in points and kept inside it")
    func areas() {
        let area = CGRect(x: 75, y: 50, width: 150, height: 100)
        #expect(ScanOverlayLook.area(CGRect(x: 0.25, y: 0.125, width: 0.5, height: 0.25), in: Self.size) == area)
        // Past the left and bottom edges, it's cut at them.
        let cut = ScanOverlayLook.area(CGRect(x: -0.125, y: 0.875, width: 0.5, height: 0.25), in: Self.size)
        #expect(cut == CGRect(x: 0, y: 350, width: 112.5, height: 50))
        // Given from its right edge, with a negative width, it's the same area.
        #expect(ScanOverlayLook.area(CGRect(x: 0.75, y: 0.125, width: -0.5, height: 0.25), in: Self.size) == area)
    }

    @Test("Aiming, and after nothing was found, one frame shows where to aim; none while the camera is unavailable")
    func aimingPlacements() {
        let aim = Placement(id: .aim, area: nil, isChosen: false)
        #expect(ScanOverlayLook.placements(phase: .aiming, found: [], chosen: nil) == [aim])
        #expect(ScanOverlayLook.placements(phase: .notFound, found: [], chosen: nil) == [aim])
        #expect(ScanOverlayLook.placements(phase: .unavailable, found: [], chosen: nil).isEmpty)
        // What the app found shows only once its phase says so, and a found phase with nothing in it aims.
        #expect(ScanOverlayLook.placements(phase: .aiming, found: Self.codes, chosen: "first") == [aim])
        #expect(ScanOverlayLook.placements(phase: .found, found: [], chosen: nil) == [aim])
    }

    @Test("Once found, the aim frame moves to the first thing found and each other has its own; the chosen is heavier")
    func foundPlacements() {
        let placements = ScanOverlayLook.placements(phase: .found, found: Self.codes, chosen: "second")
        #expect(placements == [
            Placement(id: .aim, area: Self.codes[0].area, isChosen: false),
            Placement(id: .found("second"), area: Self.codes[1].area, isChosen: true)
        ])
        let first = ScanOverlayLook.placements(phase: .found, found: Self.codes, chosen: "first")
        #expect(first.map(\.isChosen) == [true, false])
    }

    @Test("The phase shown is found only where the app found something")
    func shownPhase() {
        #expect(ScanOverlayLook.shown(.found, found: []) == .aiming)
        #expect(ScanOverlayLook.shown(.found, found: Self.codes) == .found)
        #expect(ScanOverlayLook.shown(.notFound, found: Self.codes) == .notFound)
        #expect(ScanOverlayLook.shown(.unavailable, found: []) == .unavailable)
    }

    @Test("The view is dimmed around the aim frame while aiming or after nothing was found, all over while unavailable")
    func dimming() {
        let aim = Self.standard.aimArea(in: Self.size)
        func dimming(_ phase: ScanOverlay.Phase) -> ScanOverlayLook.Dimming? {
            ScanOverlayLook.dimming(phase, in: Self.size, metrics: Self.standard)
        }
        #expect(dimming(.aiming) == .around(aim))
        #expect(dimming(.notFound) == .around(aim))
        #expect(dimming(.unavailable) == .whole)
        #expect(dimming(.found) == nil, "what was found shows clearly wherever it is")
    }

    @Test("Frames move to what was found in the theme's quick motion, and jump where motion is reduced")
    func frameMotion() {
        for style in Theme.MotionStyle.allCases where style != .reduced {
            #expect(ScanOverlayLook.frameMotion(style) == style.animation(.quick), "\(style)")
        }
        #expect(ScanOverlayLook.frameMotion(.reduced) == nil)
        let reducing = AccessibilityPreferences(reducesMotion: true)
        #expect(ResolvedTheme(theme: .glass, settings: reducing).motion == .reduced, "Reduce Motion reduces it")
    }

    // MARK: - What VoiceOver hears

    @Test("Each found item is a button by the app's name, Selected while chosen; Voice Control answers to the name")
    func foundReading() {
        let name = Text(verbatim: "Barcode")
        let item = ScanOverlayLook.foundAccessibility(name: name, isChosen: false, index: 1)
        #expect(item.label.words?.spokenEnglish == "Barcode")
        #expect(!item.traits.contains(.isSelected))
        #expect(item.activation == ViewAccessibility.ActionValue(1))
        #expect(item.inputLabels.map(\.spokenEnglish) == ["Barcode"])
        #expect(item.minimumHitSide == HitArea.minimumSize)
        let chosen = ScanOverlayLook.foundAccessibility(name: name, isChosen: true, index: 1)
        #expect(chosen.traits.contains(.isSelected))
    }

    @Test("The hint and Try Again are read first, so moving on from the hint reaches what was found")
    func hintReadFirst() {
        let panel = ScanOverlayLook.panelAccessibility
        #expect(panel.element == .container)
        let item = ScanOverlayLook.foundAccessibility(name: Text(verbatim: "Barcode"), isChosen: false, index: 0)
        #expect(panel.sortPriority > item.sortPriority)
        #expect(panel.label == .own && panel.activation == nil, "the hint keeps its words, Try Again its own")
    }

    @Test("Drawn, it's a container; once found, each found item is its own button, and the frames are skipped")
    func drawnReading() {
        let found = AppliedAccessibilityReading.values(in: Self.overlay(.found, selection: .constant("second")))
        #expect(found.contains(ScanOverlayLook.accessibility))
        #expect(found.contains(ScanOverlayLook.panelAccessibility))
        #expect(found.contains(ScanOverlayLook.foundAccessibility(name: Self.codes[0].name, isChosen: false, index: 0)))
        #expect(found.contains(ScanOverlayLook.foundAccessibility(name: Self.codes[1].name, isChosen: true, index: 1)))
        #expect(found.contains(ViewfinderFrame.accessibility))
        let aiming = AppliedAccessibilityReading.values(in: Self.overlay(.aiming))
        #expect(aiming.contains(ScanOverlayLook.accessibility))
        #expect(!aiming.contains { $0.activation != nil }, "nothing to choose while aiming")
        #expect(aiming.contains(ViewfinderFrame.accessibility))
    }

    @Test("VoiceOver moves to the hint as it appears and as the phase changes; once found, it hears how many instead")
    func cues() {
        #expect(ScanOverlayLook.cue(from: nil, to: .aiming, count: 0) == .readHint(.aiming))
        #expect(ScanOverlayLook.cue(from: nil, to: .found, count: 2) == .readHint(.found), "the hint, as it appears")
        #expect(ScanOverlayLook.cue(from: .aiming, to: .found, count: 2) == .announceFound(2))
        #expect(ScanOverlayLook.cue(from: .found, to: .notFound, count: 0) == .readHint(.notFound))
        #expect(ScanOverlayLook.cue(from: .notFound, to: .aiming, count: 0) == .readHint(.aiming))
        #expect(ScanOverlayLook.cue(from: .aiming, to: .unavailable, count: 0) == .readHint(.unavailable))
        #expect(ScanOverlayLook.cue(from: .found, to: .found, count: 3) == nil, "found is announced once")
    }

    /// The hint VoiceOver was on as the overlay appeared stays focused while the person waits: asking for focus on it
    /// again with the same value asks for nothing, so a phase's new words were never read.
    @Test("Aiming, then nothing found while VoiceOver stays on the hint: focus is asked for on the new phase's hint")
    func hintReadAgainOnItsOwnPhase() {
        let appeared = ScanOverlayLook.cue(from: nil, to: .aiming, count: 0)
        let notFound = ScanOverlayLook.cue(from: .aiming, to: .notFound, count: 0)
        #expect(appeared == .readHint(.aiming))
        #expect(notFound == .readHint(.notFound))
        #expect(appeared != notFound, "a new focus request, for the new phase's hint")
    }

    @Test("How many were found is announced in the person's language: 1 found, 2 found")
    func announcesFound() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        ScanOverlayLook.announceFound(1, locale: Locale(identifier: "en"), announcer: announcer)
        ScanOverlayLook.announceFound(2, locale: Locale(identifier: "en"), announcer: announcer)
        #expect(heard.words == ["1 found", "2 found"])
    }

    @Test("Drawn, finding something is announced once, as the phase turns found, and not again while it stays found")
    func announcesOnce() {
        let heard = HeardAnnouncements()
        let announcer = Announcer { heard.announce($0) }
        func staged(_ phase: ScanOverlay.Phase, found: [ScanOverlay.Found]) -> some View {
            Self.overlay(phase, found: found)
                .environment(\.announcer, announcer)
                .environment(\.locale, Locale(identifier: "en"))
        }
        let stage = Stage(staged(.aiming, found: []))
        #expect(heard.words.isEmpty, "the hint is read as it appears, nothing announced")
        stage.show(staged(.found, found: Self.codes))
        stage.show(staged(.found, found: Array(Self.codes.prefix(1))))
        #expect(heard.words == ["2 found"])
    }

    // MARK: - What a person does

    @Test("Activating a found item chooses it, written at info with its place, never its name or identifier")
    func activation() throws {
        let log = ComponentLog()
        let chosen = HeldValue<String?>(nil)
        let drawn = DrawnAccessibility(Self.overlay(.found, selection: chosen.binding).log(log.log))
        try drawn.activate {
            $0 == ScanOverlayLook.foundAccessibility(name: Self.codes[1].name, isChosen: false, index: 1)
        }
        #expect(chosen.value == "second")
        let written = log.sink.entries.filter { $0.category == ScanOverlayEvents.category }.map { Written($0) }
        #expect(written.last == Written(.info, "chosen index=1"))
        #expect(!log.written.contains { written in
            ["first", "second", "QR", "Barcode", "Point"].contains { written.message.contains($0) }
        })
    }

    @Test("Choosing the item already chosen changes nothing and writes nothing")
    func chooseAgain() {
        let log = ComponentLog()
        let events = ScanOverlayEvents(log: log.log)
        let chosen = HeldValue<String?>("second")
        ScanOverlayLook.choose(Self.codes[1], at: 1, selection: chosen.binding, events: events)
        #expect(chosen.value == "second")
        #expect(log.written.isEmpty)
        ScanOverlayLook.choose(Self.codes[0], at: 0, selection: chosen.binding, events: events)
        #expect(chosen.value == "first")
        #expect(log.written == [Written(.info, "chosen index=0")])
    }

    @Test("After nothing was found, Try Again shows where the app gives it; a tap is written at info, then runs it")
    func retry() {
        let log = ComponentLog()
        var retried = 0
        ScanOverlayLook.retry(events: ScanOverlayEvents(log: log.log)) { retried += 1 }
        #expect(retried == 1)
        #expect(log.written == [Written(.info, "retryTapped")])
        // Only the button draws a kit button's label: nothing found leaves no found item to choose.
        func offersButton(_ overlay: some View) -> Bool {
            AppliedAccessibilityReading.values(in: overlay).contains(ButtonChromeLook.labelAccessibility)
        }
        #expect(offersButton(Self.overlay(.notFound, found: [], onRetry: {})))
        #expect(!offersButton(Self.overlay(.notFound, found: [])), "the app gave no Try Again")
        #expect(!offersButton(Self.overlay(.aiming, found: [], onRetry: {})), "only once nothing was found")
        #expect(!offersButton(Self.overlay(.unavailable, found: [], onRetry: {})))
    }

    // MARK: - What it writes

    @Test("It writes its phase at debug as it appears and each time the phase shown changes; never what it found")
    func writesPhases() {
        let log = ComponentLog()
        func staged(_ phase: ScanOverlay.Phase, found: [ScanOverlay.Found]) -> some View {
            Self.overlay(phase, found: found)
                .environment(\.announcer, Announcer { _ in })
                .log(log.log)
        }
        let stage = Stage(staged(.aiming, found: []))
        stage.show(staged(.found, found: Self.codes))
        stage.show(staged(.found, found: []))
        stage.show(staged(.notFound, found: []))
        stage.show(staged(.unavailable, found: []))
        let written = log.sink.entries.filter { $0.category == ScanOverlayEvents.category }.map { Written($0) }
        #expect(written == [
            Written(.debug, "appeared phase=aiming"),
            Written(.debug, "phaseChanged phase=found"),
            Written(.debug, "phaseChanged phase=aiming"),
            Written(.debug, "phaseChanged phase=notFound"),
            Written(.debug, "phaseChanged phase=unavailable")
        ])
    }

}

/// How the overlay draws: frames where things are, the dimming, and the hint in every script.
extension ScanOverlayTests {
    @Test(
        "A found item's frame sits over its area, never mirrored right to left, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func framesKeepTheirPlace(family: Theme.Family, direction: LayoutDirection) throws {
        let item = ScanOverlay.Found(
            id: "code",
            area: CGRect(x: 0.125, y: 0.125, width: 0.25, height: 0.25),
            name: Text(verbatim: "QR code")
        )
        let overlay = ScanOverlay(phase: .found, found: [item], selection: .constant(nil), hint: Text(verbatim: ""))
            .frame(width: 200, height: 200)
        let pixels = try ComponentDirection.draw(overlay, in: family, direction: direction)
        // Its area is 25 to 75 points across and down, past the drawing's margin of 8, at two pixels a point; its
        // mirror image is 125 to 175 across. Four points either side allow for the frame's dark edge.
        let area = PixelFrame(left: 8 + 21, top: 8 + 21, width: 58, height: 58).scaled(by: 2)
        let mirrored = PixelFrame(left: 8 + 121, top: 8 + 21, width: 58, height: 58).scaled(by: 2)
        #expect(pixels.isVisible(inside: area), "\(family), \(direction)")
        #expect(!pixels.isVisible(inside: mirrored), "\(family), \(direction)")
    }

    @Test(
        "Aiming, the view is dimmed around the aim frame and clear inside it; unavailable, all over; found, not at all",
        arguments: Theme.Family.allCases
    )
    func dimsAroundTheAim(family: Theme.Family) throws {
        func drawn(_ phase: ScanOverlay.Phase) throws -> Pixels {
            let overlay = ScanOverlay(
                phase: phase,
                found: Self.codes,
                selection: .constant(nil),
                hint: Text(verbatim: "")
            )
            let framed = overlay.frame(width: 200, height: 300)
            return try ComponentDirection.draw(framed, in: family, direction: .leftToRight)
        }
        // The aim frame is 120 points square, 40 to 160 across and 90 to 210 down: its middle holds nothing of its
        // corners. The overlay's top-left corner is far from the aim frame and from what was found.
        let middle = PixelFrame(left: 8 + 80, top: 8 + 130, width: 40, height: 40).scaled(by: 2)
        let corner = PixelFrame(left: 8 + 4, top: 8 + 4, width: 16, height: 16).scaled(by: 2)
        let aiming = try drawn(.aiming)
        #expect(aiming.isVisible(inside: corner), "\(family): dimmed around")
        #expect(!aiming.isVisible(inside: middle), "\(family): clear inside")
        let unavailable = try drawn(.unavailable)
        #expect(unavailable.isVisible(inside: middle) && unavailable.isVisible(inside: corner), "\(family)")
        #expect(!(try drawn(.found)).isVisible(inside: corner), "\(family): nothing dimmed once found")
    }

    @Test(
        "A part of the app that widens the aim frame, as for a long, thin code, leaves more of the view clear",
        arguments: Theme.Family.allCases
    )
    func aimFrameFromTokens(family: Theme.Family) throws {
        func drawn(_ tokens: ScanOverlayTokens) throws -> Pixels {
            let overlay = ScanOverlay(phase: .aiming, selection: .constant(nil), hint: Text(verbatim: ""))
                .frame(width: 200, height: 300)
                .componentTokens(\.scanOverlay, tokens)
            return try ComponentDirection.draw(overlay, in: family, direction: .leftToRight)
        }
        // Three fifths aims from 40 to 160 points across; nine tenths from 10 to 190, and 60 to 240 down, its corners
        // reaching 45 points along each side. Between 15 and 35 across, halfway down, only the wider frame is clear.
        let edge = PixelFrame(left: 8 + 15, top: 8 + 140, width: 20, height: 20).scaled(by: 2)
        #expect(try drawn(ScanOverlayTokens()).isVisible(inside: edge), "\(family): dimmed past the standard frame")
        #expect(!(try drawn(ScanOverlayTokens(aimShare: 0.9))).isVisible(inside: edge), "\(family): clear inside")
    }

    @Test(
        "The app's hint wraps in every script at every text size, inside the overlay, with Try Again under it",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { text in
            ScanOverlay(phase: .notFound, selection: .constant(nil), hint: text, onRetry: {})
                .frame(minWidth: 0, idealWidth: 480, maxWidth: .infinity, minHeight: 0, idealHeight: 720)
        }
    }
}
