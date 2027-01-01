#if os(macOS)
import AppKit
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// What the suite's drawn tests assume of the Mac they run on. CI's macOS job and the release gate run this suite by
/// itself before the whole one, so a Mac that differs stops the run soon after the build, with the difference and what
/// it breaks at the end of the log, not as a hundred failures in tests of something else. Each failure also says what
/// the Mac reports of itself.
///
/// For the Mac alone for now: on iOS every drawing goes through one hosted view, on a simulator the run chose.
@MainActor
struct MachineCanaryTests {
    // MARK: Accessibility reports

    /// Six readings, so a log says exactly which arrive: on a hosted Mac the headings, banners and opened rows lost
    /// theirs, each a report with the focus modifier around it, while others of the same drawing arrived.
    @Test(
        "What a view reports to VoiceOver reaches the test that draws it, whatever draws it, with or without focus",
        arguments: Drawing.allCases, FocusPlace.allCases
    )
    func reportArrives(drawing: Drawing, focus: FocusPlace) {
        let report = ViewAccessibility(element: .combined, traits: .isHeader)
        var applied: [ViewAccessibility] = []
        drawing.draw(
            ReportingWords(report: report, focus: focus)
                .theme(.solid)
                .overlayPreferenceValue(AppliedAccessibility.self) { values -> Color in
                    applied = values
                    return Color.clear
                }
        )
        let arrives = applied == [report]
        #expect(arrives, """
            Drawn through \(drawing) on this Mac, a view \(focus) loses what it reports to VoiceOver, which breaks \
            every test that reads such a view's accessibility. \(Self.machine)
            """)
    }

    // MARK: Motion

    /// A dragged thumb grows, and keeps its size under Reduce Motion: a hosted Mac with the setting on drew it at 55
    /// pixels both times.
    @Test("A drawing that allows motion moves, whatever the Mac's setting")
    func allowedMotionMoves() throws {
        let moves = try Self.thumbWidth(grownBy: 1.5) { $0.allowingMotion() }
            > Self.thumbWidth(grownBy: 1) { $0.allowingMotion() }
        #expect(moves, """
            On this Mac a drawing that allows motion still holds still, which breaks every test that draws a change \
            only motion makes. \(Self.machine)
            """)
        // What a drawing that states no setting does is the Mac's to say, so it's a warning and fails nothing.
        if try Self.thumbWidth(grownBy: 1.5) { $0 } == Self.thumbWidth(grownBy: 1) { $0 } {
            Issue.record("""
                On this Mac a drawing that doesn't state its motion setting holds still, which breaks every test that \
                draws a change only motion makes and doesn't allow it. \(Self.machine)
                """, severity: .warning)
        }
    }

    // MARK: Scale

    @Test("A drawing is the same size in points at one pixel a point and at two", arguments: [1, 1.5])
    func sizeKeepsAcrossScales(growth: CGFloat) throws {
        let single = try Self.thumbWidth(grownBy: growth, scale: 1) { $0.allowingMotion() }
        let double = try Self.thumbWidth(grownBy: growth, scale: 2) { $0.allowingMotion() }
        #expect(single == double, """
            On this Mac a drawing at one pixel a point and one at two differ in size, which breaks every test that \
            measures a drawing in pixels. \(Self.machine)
            """)
    }

    /// A window takes its display's scale, whatever scale it's then drawn at: words settled in one at a pixel a point
    /// and drawn at two are enlarged, so no pixel of a thin stroke keeps the words' own colour. A hosted Mac, whose
    /// display has a pixel a point, drew none of a field's choice in its colour.
    @Test("Words settled in a window show in their own colour at two pixels a point, as tests draw them")
    func settledWordsKeepTheirColour() throws {
        let choice = FormFieldMenuLabel(shown: Text(verbatim: "Wrong item"), isChosen: true, isInvalid: false)
            .frame(width: 340)
        let image = try #require(OffscreenDrawing.settledImage(of: Self.stated(choice), scale: 2))
        let pixels = try #require(Pixels(image))
        let colour = Theme.solid.palette(for: .light).primaryText
        let inColour = pixels.count(of: colour, inColumns: 0..<pixels.width)
        #expect(inColour > 0, """
            On this Mac words settled in a window and drawn at two pixels a point lose their own colour, as on a \
            display with one, which breaks every test that finds settled words by colour. \(Self.machine)
            """)
    }

    // MARK: Text size

    @Test("A drawing that states no text size has the large one, the system's own", arguments: Drawing.allCases)
    func defaultTextSize(drawing: Drawing) {
        var textSize: DynamicTypeSize?
        drawing.draw(TextSizeReader { textSize = $0 })
        #expect(textSize == .large, """
            Drawn through \(drawing) on this Mac, a view starts at another text size than large, which breaks every \
            test that measures words without stating a size. \(Self.machine)
            """)
    }
}

extension MachineCanaryTests {
    /// What draws a view for a test on the Mac.
    enum Drawing: CaseIterable, CustomStringConvertible {
        /// What ``Stage`` draws through, and so every reading of a view's accessibility.
        case imageRenderer
        /// What ``OffscreenDrawing`` draws through.
        case hostingView

        var description: String {
            switch self {
            case .imageRenderer: "ImageRenderer"
            case .hostingView: "NSHostingView"
            }
        }

        @MainActor
        func draw(_ view: some View) {
            switch self {
            case .imageRenderer: _ = Stage(view)
            case .hostingView: _ = OffscreenDrawing.image(of: view)
            }
        }
    }

    /// Where SwiftUI's focus modifier sits beside what a view reports.
    enum FocusPlace: CaseIterable, CustomStringConvertible {
        case none
        case outside
        case inside

        var description: String {
            switch self {
            case .none: "without accessibilityFocused"
            case .outside: "with accessibilityFocused outside its report"
            case .inside: "with accessibilityFocused inside its report"
            }
        }
    }

    /// A word that reports `report`, with the focus modifier in its `focus` place.
    private struct ReportingWords: View {
        let report: ViewAccessibility
        let focus: FocusPlace

        @AccessibilityFocusState private var isFocused: Bool

        var body: some View {
            let words = Text(verbatim: "Nearby")
            switch focus {
            case .none: words.viewAccessibility(report)
            case .outside: words.viewAccessibility(report).accessibilityFocused($isFocused)
            case .inside: words.accessibilityFocused($isFocused).viewAccessibility(report)
            }
        }
    }

    /// Hands the text size it's drawn at to `read`.
    private struct TextSizeReader: View {
        let read: (DynamicTypeSize) -> Void

        @Environment(\.dynamicTypeSize) private var textSize

        var body: some View {
            read(textSize)
            return Text(verbatim: "Nearby")
        }
    }

    /// `view` with every setting a drawing takes from the Mac stated, but motion: each test states that itself.
    private static func stated(_ view: some View) -> some View {
        view
            .padding(8)
            .theme(.solid)
            .environment(\.colorScheme, .light)
            .environment(\._accessibilityReduceTransparency, true)
    }

    /// How wide a dragged thumb that grows by `growth` is drawn, in points, at `scale` pixels a point, under what
    /// `motion` states of motion.
    private static func thumbWidth(
        grownBy growth: CGFloat,
        scale: Int = 2,
        motion: (AnyView) -> some View
    ) throws -> Double {
        let thumb = RangeSliderThumbFace(isDragging: true, isFocused: false, draggingScale: growth)
            .frame(width: 64, height: 64)
        let image = try #require(OffscreenDrawing.image(of: motion(AnyView(stated(thumb))), scale: scale))
        let pixels = try #require(Pixels(image))
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).alpha > 0 }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        return Double(last - first + 1) / Double(scale)
    }

    /// What this Mac reports of itself, as each failure gives it.
    private static let machine: String = {
        let workspace = NSWorkspace.shared
        func state(_ isOn: Bool) -> String { isOn ? "on" : "off" }
        return """
            This Mac: macOS \(ProcessInfo.processInfo.operatingSystemVersionString), \
            Reduce Motion \(state(workspace.accessibilityDisplayShouldReduceMotion)), \
            Reduce Transparency \(state(workspace.accessibilityDisplayShouldReduceTransparency)), \
            display scale \(NSScreen.main.map { "\($0.backingScaleFactor)" } ?? "unknown, with no display").
            """
    }()
}
#endif
