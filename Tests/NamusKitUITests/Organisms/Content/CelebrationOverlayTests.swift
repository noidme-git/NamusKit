import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CelebrationOverlayTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = CelebrationOverlayLook

    static let people = [Avatar("Asha", size: .extraLarge), Avatar("Ravi", size: .extraLarge)]
    static let title = Text(verbatim: "It's a match")
    static let message = Text(verbatim: "You and Ravi like each other.")

    static func overlay(primary: @escaping () -> Void = {}, secondary: (() -> Void)? = {}) -> some View {
        CelebrationOverlay(
            Self.title,
            message: Self.message,
            people: Self.people,
            primary: BarAction(String("Send a message"), action: primary),
            secondary: secondary.map { BarAction(String("Keep browsing"), action: $0) }
        )
        .frame(width: 360, height: 560)
    }

    @Test("The first action runs the app's action, written at info")
    func primary() {
        let log = ComponentLog()
        var taken = 0
        let action = BarAction(String("Send a message")) { taken += 1 }
        Look.primary(action, events: CelebrationOverlayEvents(log: log.log))
        #expect(taken == 1)
        #expect(log.written == [Written(.info, "primaryTapped")])
    }

    @Test("The second action runs from its button or VoiceOver's escape, written at info with how it was asked for")
    func secondary() {
        let log = ComponentLog()
        var taken = 0
        let action = BarAction(String("Keep browsing")) { taken += 1 }
        let events = CelebrationOverlayEvents(log: log.log)
        Look.secondary(action, source: .button, events: events)
        Look.secondary(action, source: .escape, events: events)
        #expect(taken == 2)
        #expect(log.written == [
            Written(.info, "secondaryTapped source=button"),
            Written(.info, "secondaryTapped source=escape")
        ])
    }

    @Test("The Escape key runs the second action, written as the keyboard's; with none, or one that's off, it goes on")
    func escapeKey() {
        let log = ComponentLog()
        let events = CelebrationOverlayEvents(log: log.log)
        var taken = 0
        let keepBrowsing = BarAction(String("Keep browsing")) { taken += 1 }
        let off = BarAction(String("Keep browsing"), isEnabled: false) { taken += 1 }
        #expect(Look.escape(keepBrowsing, source: .keyboard, events: events))
        #expect(!Look.escape(nil, source: .keyboard, events: events))
        #expect(!Look.escape(off, source: .keyboard, events: events), "an action that's off isn't taken by escape")
        #expect(taken == 1)
        #expect(log.written == [Written(.info, "secondaryTapped source=keyboard")])
    }

    @Test("VoiceOver's escape is offered only while the second action can be taken, as its button can")
    func escapeFollowsTheAction() {
        func applied(_ secondary: BarAction?) -> [ViewAccessibility] {
            AppliedAccessibilityReading.values(
                in: CelebrationOverlay(
                    Self.title,
                    people: Self.people,
                    primary: BarAction(String("Send a message")) {},
                    secondary: secondary
                )
                .frame(width: 360, height: 560)
            )
        }
        let off = BarAction(String("Keep browsing"), isEnabled: false) {}
        #expect(applied(BarAction(String("Keep browsing")) {}).contains(Look.accessibility(canEscape: true)))
        #expect(applied(off).contains(Look.accessibility(canEscape: false)))
        #expect(applied(nil).contains(Look.accessibility(canEscape: false)))
    }

    @Test("It writes at notice that it showed, with how many faces, and that it went; never the app's words")
    func shownAndDismissed() {
        let log = ComponentLog()
        let stage = Stage(Shown(isShown: true) { Self.overlay() }.log(log.log))
        stage.show(Shown(isShown: false) { Self.overlay() }.log(log.log))
        #expect(log.written == [Written(.notice, "shown people=2"), Written(.notice, "dismissed")])
        #expect(!log.written.contains { $0.message.contains("match") || $0.message.contains("Ravi") })
    }

    /// ``probed()`` in 320 by 300 points, as a phone on its side gives: less than it takes in the comfortable themes,
    /// where it scrolls.
    static func short() throws -> some View {
        try probed().frame(width: 320, height: 300)
    }

    /// The rows of pixels ``short()``'s space takes: 300 points at 2 pixels a point, inside the drawing's 8 points of
    /// padding.
    static let shortRoom = 16..<(16 + 600)

    /// A celebration whose faces, the first thing it shows, are photos in the first probe colour, and whose second
    /// action's words, the last, are in the second.
    static func probed() throws -> CelebrationOverlay {
        let face = try ComponentDirection.probeImage(ComponentDirection.red)
        return CelebrationOverlay(
            Self.title,
            message: Self.message,
            people: [Avatar("Asha", image: face, size: .extraLarge), Avatar("Ravi", image: face, size: .extraLarge)],
            primary: BarAction(String("Send a message")) {},
            secondary: BarAction(ComponentDirection.probe(ComponentDirection.blue)) {}
        )
    }

    @Test("It's a group marked modal, its title a heading, and VoiceOver's escape runs the second action")
    func accessibility() throws {
        let applied = AppliedAccessibilityReading.values(in: Self.overlay())
        #expect(applied.contains(Look.accessibility(canEscape: true)))
        #expect(Look.accessibility(canEscape: true).traits.contains(.isModal), "the screen behind it isn't reached")
        #expect(Look.accessibility(canEscape: true).element == .container)
        #expect(applied.contains(Look.titleAccessibility(Self.title)))
        #expect(Look.titleAccessibility(Self.title).traits.contains(.isHeader))
        var escaped = 0
        let drawn = DrawnAccessibility(Self.overlay(secondary: { escaped += 1 }))
        try drawn.escape()
        #expect(escaped == 1)
        #expect(Look.accessibility(canEscape: false).escape == nil, "with one action, escape goes on to the screen")
        #expect(Look.accessibility(canEscape: true).escape != nil)
    }

    @Test(
        "It draws whole in every theme, in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        // Room around it for an elevated theme's shadow under its surface, which spreads past its blur's radius.
        try ComponentDirection.expectDraws(
            Self.overlay().padding(48),
            width: 456,
            height: 656,
            family: family,
            direction: direction
        )
    }

    @Test(
        "In a short space it scrolls from the top: its faces show inside the space, not cut off above it",
        arguments: Theme.Family.allCases
    )
    func shortSpace(family: Theme.Family) throws {
        let top = try ComponentDirection.draw(try Self.short(), in: family, direction: .leftToRight)
        let faces = top.rows(showing: ComponentDirection.red)
        #expect(!faces.isEmpty && faces.allSatisfy(Self.shortRoom.contains), "\(family): the faces show inside it")
    }

    @Test("Where it all fits, the faces and words sit in the middle of the space above the actions, which grows")
    func centred() throws {
        func facesTop(height: CGFloat) throws -> Int {
            let pixels = try ComponentDirection.draw(
                try Self.probed().frame(width: 360, height: height),
                in: .solid,
                direction: .leftToRight
            )
            return try #require(pixels.rows(showing: ComponentDirection.red).first)
        }
        // 200 points more are shared by the space over the faces and the space under the words: the faces move down
        // by about half of them, 200 pixels at 2 a point.
        let moved = try facesTop(height: 760) - facesTop(height: 560)
        #expect(moved > 120, "moved \(moved) pixels")
    }

    @Test(
        "A title in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            CelebrationOverlay(
                title,
                people: Self.people,
                primary: BarAction(String("Send a message")) {},
                secondary: BarAction(String("Keep browsing")) {}
            )
        }
    }

    @Test(
        "Its faces, words and both actions stay inside it on a narrow phone, up to the largest text size",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            CelebrationOverlay(
                Self.title,
                message: Self.message,
                people: Self.people,
                primary: BarAction(String("Send a message")) {},
                secondary: BarAction(String("Keep browsing")) {}
            ),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
