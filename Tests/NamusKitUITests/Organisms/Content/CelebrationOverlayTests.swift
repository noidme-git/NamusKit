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

    @Test("It writes at notice that it showed, with how many faces, and that it went; never the app's words")
    func shownAndDismissed() {
        let log = ComponentLog()
        let stage = Stage(Shown(isShown: true) { Self.overlay() }.log(log.log))
        stage.show(Shown(isShown: false) { Self.overlay() }.log(log.log))
        #expect(log.written == [Written(.notice, "shown people=2"), Written(.notice, "dismissed")])
        #expect(!log.written.contains { $0.message.contains("match") || $0.message.contains("Ravi") })
    }

    @Test("VoiceOver stays inside it, reads the title as a heading first, and escape runs the second action")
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
