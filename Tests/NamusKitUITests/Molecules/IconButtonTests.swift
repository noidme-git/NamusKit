import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

struct IconButtonTests {
    @Test("An icon button is a circle where the theme's controls are capsules, else the medium corners, as buttons are")
    func shape() {
        #expect(Theme.Corners.rounded.squareControl == .circle)
        #expect(Theme.Corners.round.squareControl == .circle)
        let sharp = Theme.Corners.sharp
        #expect(sharp.squareControl == .roundedRectangle(radius: sharp.medium))
        #expect(sharp.button == .roundedRectangle(radius: sharp.medium))
        #expect(Theme.solid.corners.squareControl != .circle && Theme.outlined.corners.squareControl != .circle)
    }

    /// The metrics of an icon button of `size` in `theme`, at `density`, with text at `textScale` times its size.
    static func metrics(
        _ size: ControlSize,
        density: Theme.Density = .regular,
        textScale: CGFloat = 1,
        tokens: IconButtonTokens = IconButtonTokens()
    ) -> IconButtonMetrics {
        let theme = ResolvedTheme(theme: Theme(density: density), settings: .standard)
        return IconButtonMetrics(tokens, size: size, in: theme, textScale: textScale)
    }

    @Test("At the regular density, the button grows with the control size")
    func diameters() {
        let diameters = ButtonMetricsTests.sizes.map { Self.metrics($0).diameter }
        #expect(diameters == [24, 30, 36, 44, 52])
    }

    @Test("Denser themes draw smaller buttons, and each still grows with the control size")
    func diametersByDensity() {
        for size in ButtonMetricsTests.sizes {
            let compact = Self.metrics(size, density: .compact).diameter
            let regular = Self.metrics(size, density: .regular).diameter
            let comfortable = Self.metrics(size, density: .comfortable).diameter
            #expect(compact < regular && regular < comfortable, "\(size)")
        }
        for density in Theme.Density.allCases {
            let diameters = ButtonMetricsTests.sizes.map { Self.metrics($0, density: density).diameter }
            #expect(diameters == diameters.sorted() && Set(diameters).count == diameters.count, "\(density)")
        }
    }

    @Test("The symbol fills a little under half the button, in whole points, in the label role's weight",
          arguments: ButtonMetricsTests.sizes)
    func symbolSize(size: ControlSize) throws {
        let metrics = Self.metrics(size)
        let symbol = try #require(metrics.symbol.pointSize)
        #expect(symbol == (metrics.diameter * IconButtonMetrics.symbolScale).rounded())
        #expect(symbol > metrics.diameter * 0.4)
        #expect(symbol < metrics.diameter * 0.5)
        #expect(metrics.symbol.role == .label && metrics.symbol.coloring == .inherited)
    }

    @Test("With Dynamic Type the button grows with the text, to at most twice its size, and never shrinks", arguments: [
        (0.8, 36), (1, 36), (1.25, 45), (1.5, 54), (2, 72), (3.5, 72)
    ] as [(CGFloat, CGFloat)])
    func growsWithText(textScale: CGFloat, diameter: CGFloat) {
        #expect(Self.metrics(.regular, textScale: textScale).diameter == diameter)
    }

    @Test("Styles take the button styles' words: in the accent, or on the floating surface, unless told otherwise")
    func styles() {
        #expect(IconButton.Style.borderless == .borderless(.accent))
        #expect(IconButton.Style.primary == .primary(.accent))
        #expect(IconButton.Style.secondary == .secondary(.accent))
        #expect(IconButton.Style.floating == .floating())
        #expect(IconButton.Style.floating == .floating(over: .content, tint: nil))
        #expect(IconButton.Style.floating != .floating(over: .media))
        #expect(IconButton.Style.floating != .floating(tint: .accent))
        #expect(IconButton.Style.primary != .primary(.danger))
        #expect(IconButton.Style.borderless != .primary)
        #expect(IconButton.Style.primary != .secondary)
    }

    @Test("Each style carries the tone and backdrop it's drawn with, so nothing is set and then ignored")
    func stylesCarryTheirTone() {
        #expect(IconButton.Style.borderless(.warning).kind == .solid(.borderless, .warning))
        #expect(IconButton.Style.primary(.success).kind == .solid(.prominent, .success))
        #expect(IconButton.Style.secondary(.danger).kind == .solid(.tinted, .danger))
        #expect(IconButton.Style.floating(over: .media, tint: .danger).kind == .floating(.media, tint: .danger))
    }

    @Test("A floating button sits on the floating-control surface, or over media on the media one")
    func backdrops() {
        #expect(FloatingButtonStyle.Backdrop.content.role == .floatingControl)
        #expect(FloatingButtonStyle.Backdrop.media.role == .overlayOnMedia)
    }

    @Test("A tap is written at info with the button's style and role, never its name or symbol, and then acts")
    @MainActor
    func tapLogs() {
        let taps = [
            Tap(style: .borderless, role: nil, message: "tapped style=borderless role=none"),
            Tap(style: .primary(.danger), role: .destructive, message: "tapped style=primary role=destructive"),
            Tap(style: .secondary, role: .cancel, message: "tapped style=secondary role=cancel"),
            Tap(style: .floating, role: .confirm, message: "tapped style=floating role=confirm"),
            Tap(
                style: .floating(over: .media, tint: .accent),
                role: .close,
                message: "tapped style=floatingOverMedia role=close"
            )
        ]
        for tap in taps {
            let sink = InMemoryLogSink()
            let counter = TapCounter()
            let button = IconButton(LogCoverageTests.appText, systemImage: "trash", style: tap.style, role: tap.role) {
                counter.taps += 1
            }
            button.tap(log: Log(category: "app", sink: sink, minimumLevel: .debug))
            #expect(sink.entries.map(\.message) == [tap.message])
            #expect(sink.entries.map(\.level) == [.info])
            #expect(sink.entries.map(\.category) == ["ui.icon-button"])
            #expect(counter.taps == 1)
        }
    }
}

/// An icon button's style and role, and the entry a tap on it must write.
private struct Tap {
    let style: IconButton.Style
    let role: ButtonRole?
    let message: String
}

/// Counts the taps a button's action receives.
@MainActor
private final class TapCounter {
    var taps = 0
}

@MainActor
struct IconButtonTitleTests {
    @Test("A button named by a Text runs its action and writes its tap as any other, never its name")
    func textTitle() {
        let sink = InMemoryLogSink()
        var taps = 0
        let button = IconButton(Text(verbatim: "Kq3 Close"), systemImage: "xmark", style: .borderless(.warning)) {
            taps += 1
        }
        button.tap(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        #expect(taps == 1)
        #expect(sink.entries.map(\.message) == ["tapped style=borderless role=none"])
    }
}

@MainActor
struct IconButtonAccessibilityTests {
    @Test("VoiceOver and Voice Control know an icon button by its name, from each way of giving one")
    func iconButtonName() {
        // Each way of naming it, with the name VoiceOver reads.
        let buttons = [
            (IconButton("Share", systemImage: "square.and.arrow.up") {}, Text("Share")),
            (
                IconButton(LocalizedStringResource("Share"), systemImage: "square.and.arrow.up") {},
                Text(LocalizedStringResource("Share"))
            ),
            (IconButton(String("Share"), systemImage: "square.and.arrow.up") {}, Text(String("Share"))),
            (
                IconButton(Text(verbatim: "Share"), systemImage: "square.and.arrow.up", style: .floating) {},
                Text(verbatim: "Share")
            )
        ]
        for (button, name) in buttons {
            #expect(button.accessibility.label == .words(.given(name)))
            #expect(!button.accessibility.isHidden)
        }
    }

    @Test("Activating a drawn icon button, as VoiceOver and Voice Control do, runs its tap, written as a touch's")
    func activation() throws {
        let log = ComponentLog()
        var taps = 0
        let button = IconButton(String("Share"), systemImage: "square.and.arrow.up", role: .confirm) { taps += 1 }
        try DrawnAccessibility(button.log(log.log)).activate(named: "Share")
        #expect(taps == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped style=borderless role=confirm")])
        // A disabled button never acts, however it's asked.
        try DrawnAccessibility(button.disabled(true).log(log.log)).activate(named: "Share")
        #expect(taps == 1)
        #expect(log.written.count == 1)
    }

    /// Several buttons alike on a screen, as each card's Share in a grid, all read "Share": VoiceOver didn't say what
    /// each one acts on.
    @Test("A spoken name is read in place of the name; Voice Control answers to the name, then to it, then the others")
    func spokenName() throws {
        let log = ComponentLog()
        var taps = 0
        let button = IconButton(
            title: Text(verbatim: "Share"),
            spokenName: Text(verbatim: "Share Birthday ideas"),
            otherNames: [Text(verbatim: "Send")],
            systemImage: "square.and.arrow.up",
            style: .floating,
            role: nil
        ) { taps += 1 }
        let words = AccessibilityWords(button.accessibility)
        #expect(words.label == "Share Birthday ideas")
        #expect(words.inputLabels == ["Share", "Share Birthday ideas", "Send"], "the name it shows first")
        try DrawnAccessibility(button.log(log.log)).activate(named: "Share Birthday ideas")
        #expect(taps == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "tapped style=floating role=none")])
    }
}

/// A borderless icon button showed only its symbol with Button Shapes on, so nothing set it apart from a mark that
/// isn't a button.
@MainActor
struct IconButtonShapeTests {
    /// The pixels of a borderless icon button in `style`, in the solid theme, light, with the system's Button Shapes
    /// setting on or off.
    static func pixels(_ style: IconButton.Style, showsButtonShapes: Bool) throws -> Pixels {
        let view = IconButton(String("Share"), systemImage: "square.and.arrow.up", style: style) {}
            .padding(4)
            .theme(.solid)
            .environment(\.colorScheme, .light)
            .environment(\._accessibilityShowButtonShapes, showsButtonShapes)
        return try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
    }

    @Test("With Button Shapes on, a borderless icon button draws the theme's control edge round it; off, none")
    func borderlessEdge() throws {
        let outline = Theme.solid.palette(for: .light).outline
        let plain = try Self.pixels(.borderless, showsButtonShapes: false)
        #expect(plain.count(of: outline, inColumns: 0..<plain.width) == 0)
        let shaped = try Self.pixels(.borderless, showsButtonShapes: true)
        #expect(shaped.count(of: outline, inColumns: 0..<shaped.width) > 100, "a thin edge all round the button")
        #expect(shaped.width == plain.width && shaped.height == plain.height, "the edge takes no room")
    }
}
