import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct LocationCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = LocationCardLook

    /// Monday, 30 November 2026, 00:53:20 UTC: the injected clock.
    static let now = Date(timeIntervalSince1970: 1_796_000_000)
    static let calendar: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = .gmt
        return calendar
    }()

    static let english = Locale(identifier: "en_US")
    static let place = PlaceSummary(
        id: "cafe",
        name: Text(verbatim: "Corner Café"),
        address: Text(verbatim: "12 Market Road"),
        snapshot: ImageReference(id: "map")
    )
    static let bare = PlaceSummary(id: "stop", name: Text(verbatim: "Bus stop"))
    static let live = LocationCard.Sharing.live(
        until: now.addingTimeInterval(3_600),
        updated: now.addingTimeInterval(-300)
    )

    @Test("A place stays a place; a live location is live until its end, then ended, as is one the app ended")
    func phases() {
        #expect(Look.phase(.place, at: Self.now) == .place)
        #expect(Look.phase(Self.live, at: Self.now) == .live)
        #expect(Look.phase(Self.live, at: Self.now.addingTimeInterval(3_599)) == .live)
        #expect(Look.phase(Self.live, at: Self.now.addingTimeInterval(3_600)) == .ended)
        #expect(Look.phase(.ended, at: Self.now) == .ended)
    }

    @Test("Live, it says until when, in the locale's time, and how long ago it moved; ended, that it has; else none")
    func status() {
        let end = Self.now.addingTimeInterval(3_600)
        let time = end.formatted(
            TimestampFormat.timeStyle(calendar: Self.calendar, timeZone: .gmt).locale(Self.english)
        )
        func lines(_ sharing: LocationCard.Sharing, at now: Date) -> [String] {
            Look.status(sharing, at: now, calendar: Self.calendar, timeZone: .gmt, locale: Self.english)
                .map { String(localized: $0) }
        }
        #expect(lines(Self.live, at: Self.now) == ["Live until \(time)", "Updated 5 min. ago"])
        let justMoved = LocationCard.Sharing.live(until: end, updated: Self.now.addingTimeInterval(-30))
        #expect(lines(justMoved, at: Self.now) == ["Live until \(time)", "Updated now"])
        #expect(lines(Self.live, at: end) == ["Live location ended"])
        #expect(lines(.ended, at: Self.now) == ["Live location ended"])
        #expect(lines(.place, at: Self.now).isEmpty)
    }

    @Test("Stop sharing shows only while it's live, and only where the app can stop it")
    func stop() {
        #expect(Look.showsStop(.live, canStop: true))
        #expect(!Look.showsStop(.live, canStop: false))
        #expect(!Look.showsStop(.ended, canStop: true))
        #expect(!Look.showsStop(.place, canStop: true))
    }

    @Test("VoiceOver hears one button by the place's name, with its address and where the sharing stands as its value")
    func spoken() {
        let reading = Look.accessibility(
            name: Self.place.name,
            details: [Text(verbatim: "12 Market Road"), Text(verbatim: "Live until 1:53 AM")]
        )
        #expect(reading.spokenGivenLabel == "Corner Café")
        #expect(reading.value?.spokenEnglish == "12 Market Road, Live until 1:53 AM")
        #expect(reading.traits.contains(.isButton))
        #expect(reading.inputLabels.map(\.spokenEnglish) == ["Corner Café"])
        #expect(Look.accessibility(name: Self.bare.name, details: []).value == nil)
    }

    @Test("A tap opens the place through the app and a stop stops sharing, each written at info, never the place")
    func taps() {
        let log = ComponentLog()
        let events = LocationCardEvents(log: log.log)
        var opened = 0
        var stopped = 0
        Look.open(events: events) { opened += 1 }
        Look.stop(events: events) { stopped += 1 }
        #expect(opened == 1)
        #expect(stopped == 1)
        #expect(log.written == [Written(.info, "opened"), Written(.info, "stopTapped")])
    }

    @Test("Drawn, a double tap on the card opens it; it writes its phase as it appears, never the place's words")
    func drawn() throws {
        let log = ComponentLog()
        var opened = 0
        let sharing = LocationCard.Sharing.live(until: .now.addingTimeInterval(3_600), updated: .now)
        let card = DrawnAccessibility(
            LocationCard(Self.place, sharing: sharing) { opened += 1 } onStop: {}
                .log(log.log)
        )
        try card.activate { AccessibilityWords($0).label == "Corner Café" }
        #expect(opened == 1)
        #expect(log.written.contains(Written(.debug, "appeared phase=live")))
        #expect(log.written.contains(Written(.info, "opened")))
        #expect(!log.written.contains { $0.message.contains("Corner") || $0.message.contains("Market") })
    }

    @Test(
        "It draws in each direction, in every theme: a place, a live location of one's own, and one that ended",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let nothing = {}
        let live = LocationCard.Sharing.live(until: .now.addingTimeInterval(3_600), updated: .now)
        // Nothing past the cards' own edges; room below for the themes' wider spacing.
        let all = VStack(spacing: 16) {
            LocationCard(Self.place, onOpen: nothing)
            LocationCard(Self.place, sharing: live, onOpen: nothing, onStop: nothing)
            LocationCard(Self.bare, sharing: .ended, onOpen: nothing)
        }
        try ComponentDirection.expectDraws(all, width: 300, height: 760, family: family, direction: direction)
    }

    /// The sharer's face sat inside the card's one element, which reads only the words it's given: VoiceOver never
    /// said whose location it was.
    @Test("VoiceOver reads whose location it is first, where the app gives the sharer; it opens by the place's name")
    func sharer() throws {
        var opened = 0
        let card = DrawnAccessibility(
            LocationCard(Self.place, sharing: .ended, sharer: Avatar("Asha Rao", size: .small)) { opened += 1 }
        )
        let shared = try #require(card.applied.first { AccessibilityWords($0).label == "Corner Café" })
        #expect(AccessibilityWords(shared).value == "Asha Rao, 12 Market Road, Live location ended")
        try card.activate { AccessibilityWords($0).label == "Corner Café" }
        #expect(opened == 1)
        let symbol = DrawnAccessibility(LocationCard(Self.place, sharing: .ended) {})
        let unshared = try #require(symbol.applied.first { AccessibilityWords($0).label == "Corner Café" })
        #expect(AccessibilityWords(unshared).value == "12 Market Road, Live location ended")
        let nameless = Look.details(sharer: "", address: nil, status: [])
        #expect(nameless.isEmpty, "a face with no name adds nothing to read")
    }

    @Test(
        "With the sharer's face as the pin it draws in each direction, in every theme, on a map and without one",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func sharerInEachDirection(family: Theme.Family, direction: LayoutDirection) throws {
        let nothing = {}
        let live = LocationCard.Sharing.live(until: .now.addingTimeInterval(3_600), updated: .now)
        let face = Avatar("Asha Rao", size: .small)
        let both = VStack(spacing: 16) {
            LocationCard(Self.place, sharing: live, sharer: face, onOpen: nothing, onStop: nothing)
            LocationCard(Self.bare, sharing: live, sharer: face, onOpen: nothing)
        }
        try ComponentDirection.expectDraws(both, width: 300, height: 560, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        let nothing = {}
        let live = LocationCard.Sharing.live(until: .now.addingTimeInterval(3_600), updated: .now)
        try ComponentScripts.expectInside(
            LocationCard(Self.place, sharing: live, onOpen: nothing, onStop: nothing),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("The space between its parts comes from the location card tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(LocationCardSpacing(LocationCardTokens(), in: theme).spacing == theme.spacing.small)
        let custom = LocationCardSpacing(LocationCardTokens(spacing: 6), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(LocationCardTokens(spacing: 4).overridden(by: LocationCardTokens()).spacing == 4)
    }
}
