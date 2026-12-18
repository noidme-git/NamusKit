import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct ShipmentTimelineTests {
    typealias Written = LogCoverageTests.Written

    static let date = Date(timeIntervalSince1970: 1_796_000_000)
    static let attempt = Text(verbatim: "Delivery attempted. We'll try again tomorrow.")

    /// A parcel out for delivery after a failed attempt, which the carrier reported at the stage it's at.
    static let attempted = [
        ShipmentStage(ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: date, status: .complete)),
        ShipmentStage(
            ProgressStep(id: "out", title: Text(verbatim: "Out for delivery"), date: date, status: .current),
            exception: attempt
        ),
        ShipmentStage(ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), status: .upcoming))
    ]

    /// The same parcel delivered the day after: the attempt is behind it.
    static let delivered = [
        ShipmentStage(ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: date, status: .complete)),
        ShipmentStage(
            ProgressStep(id: "out", title: Text(verbatim: "Out for delivery"), date: date, status: .complete),
            exception: attempt
        ),
        ShipmentStage(ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), date: date, status: .complete))
    ]

    /// The same parcel out for delivery before the carrier reported the attempt.
    static let outForDelivery = attempted.map { ShipmentStage($0.step) }

    /// The photos of the products in the parcel.
    static let items = [
        ImageReference(id: "kettle", accessibilityLabel: Text(verbatim: "Kettle")),
        ImageReference(id: "mug", accessibilityLabel: Text(verbatim: "Mug"))
    ]

    static func timeline(_ stages: [ShipmentStage], onHelp: (() -> Void)? = {}) -> some View {
        ShipmentTimeline(stages, arrival: Text(verbatim: "Arriving tomorrow"), onHelp: onHelp)
            .frame(width: 360)
    }

    /// What `log` holds under the tracking's own category.
    static func own(_ log: ComponentLog) -> [Written] {
        log.sink.entries.filter { $0.category == ShipmentTimelineEvents.category }.map { Written($0) }
    }

    @Test("The problem shown is the exception at the latest stage reached, with its place; one passed since isn't")
    func problem() {
        #expect(ShipmentTimelineLook.problem(in: Self.attempted) == .init(index: 1, words: Self.attempt))
        #expect(ShipmentTimelineLook.problem(in: Self.delivered) == nil)
        #expect(ShipmentTimelineLook.problem(in: []) == nil)
        let unreached = Self.attempted.map { stage in
            var step = stage.step
            step.status = .upcoming
            return ShipmentStage(step, exception: stage.exception)
        }
        #expect(ShipmentTimelineLook.problem(in: unreached) == nil)
    }

    @Test("A problem is written once as it shows, a warning with its stage's number and never its words")
    func problemShown() {
        let log = ComponentLog()
        let stage = Stage(Self.timeline(Self.attempted).log(log.log))
        stage.show(Self.timeline(Self.attempted).log(log.log))
        stage.show(Self.timeline(Self.delivered).log(log.log))
        let expected = [Written(.notice, "shown stage=2 status=current"), Written(.warning, "problemShown stage=2")]
        #expect(Self.own(log) == expected)
        #expect(!log.written.contains { $0.message.contains("attempted") || $0.message.contains("Arriving") })
        let arriving = ComponentLog()
        let later = Stage(Self.timeline(Self.outForDelivery).log(arriving.log))
        later.show(Self.timeline(Self.attempted).log(arriving.log))
        #expect(Self.own(arriving) == expected, "a problem that arrives later, as it shows")
    }

    /// Nothing said the tracking showed, or at which stage, so a log of a person's complaint about a parcel couldn't
    /// say what they saw.
    @Test("As it appears it writes the latest stage reached, at notice, with its number and status, or that none is")
    func shown() {
        func written(_ stages: [ShipmentStage]) -> [Written] {
            let log = ComponentLog()
            _ = Stage(Self.timeline(stages).log(log.log))
            return log.sink.entries.filter { $0.category == ShipmentTimelineEvents.category }.map { Written($0) }
        }
        #expect(written(Self.delivered) == [Written(.notice, "shown stage=3 status=complete")])
        let unreached = Self.delivered.map { stage in
            var step = stage.step
            step.status = .upcoming
            return ShipmentStage(step)
        }
        #expect(written(unreached) == [Written(.notice, "shown stage=none")])
        #expect(written([]) == [Written(.notice, "shown stage=none")])
    }

    /// A problem that arrived while the tracking showed was drawn, and never announced.
    @Test("A problem that arrives while it shows is announced, VoiceOver moved to it; one there to start with isn't")
    func announcesArrivals() {
        func announced(_ log: ComponentLog) -> [String] {
            log.sink.entries.filter { $0.category == BannerEvents.category && $0.message.hasPrefix("announced") }
                .map(\.message)
        }
        let heard = HeardAnnouncements()
        let arriving = ComponentLog()
        func timeline(_ stages: [ShipmentStage]) -> some View {
            Self.timeline(stages)
                .log(arriving.log)
                .environment(\.announcer, Announcer { heard.announce($0) })
        }
        let stage = Stage(timeline(Self.outForDelivery))
        #expect(announced(arriving).isEmpty)
        stage.show(timeline(Self.attempted))
        // The problem is the app's Text, which the kit can't speak, so the banner moves VoiceOver to its words.
        #expect(announced(arriving) == ["announced spoken=false"])
        #expect(heard.words.isEmpty, "the stage didn't change, so the stages announce nothing")
        stage.show(timeline(Self.attempted))
        #expect(announced(arriving).count == 1, "once")
        let fromStart = ComponentLog()
        _ = Stage(Self.timeline(Self.attempted).log(fromStart.log))
        #expect(announced(fromStart).isEmpty, "read in its place")
        let silenced = ComponentLog()
        let quiet = Stage(Self.timeline(Self.outForDelivery).bannerAnnounces(.never).log(silenced.log))
        quiet.show(Self.timeline(Self.attempted).bannerAnnounces(.never).log(silenced.log))
        #expect(announced(silenced).isEmpty, "the app said never")
    }

    @Test("Each problem that arrives while it shows is a banner of its own, announced as it first shows")
    func problemArrivals() {
        let attempted = ShipmentTimelineLook.problem(in: Self.attempted)
        let other = ShipmentTimelineLook.Problem(index: 2, words: Text(verbatim: "Held at customs"))
        var arrivals = ShipmentTimelineLook.ProblemArrivals()
        #expect(arrivals.banner(for: attempted) == 0, "there as it appears")
        #expect(arrivals.announcement(for: attempted, asked: .whenPresented) == .whenPresented, "read in its place")
        arrivals.shows(attempted)
        #expect(arrivals.banner(for: attempted) == 0, "the same banner as it's drawn again")
        #expect(arrivals.banner(for: other) == 1, "another arrives: a new banner")
        #expect(arrivals.announcement(for: other, asked: .whenPresented) == .whenFirstShown)
        #expect(arrivals.announcement(for: other, asked: .never) == .never)
        arrivals.shows(other)
        #expect(arrivals.banner(for: other) == 1)
        arrivals.shows(nil)
        #expect(arrivals.banner(for: attempted) == 2, "back again after none: newly shown")
        var empty = ShipmentTimelineLook.ProblemArrivals()
        empty.shows(nil)
        #expect(empty.isArrival(attempted))
        #expect(!empty.isArrival(nil))
    }

    @Test("Each item's photo is keyed by its own reference, a photo given twice by which time it comes")
    func keyedItems() {
        let kettle = ImageReference(id: "kettle")
        let mug = ImageReference(id: "mug")
        let keys = ShipmentTimelineLook.keyed([kettle, mug, kettle]).map(\.id)
        #expect(Set(keys).count == 3, "every key is its own")
        #expect(keys.map(\.referenceID) == ["kettle", "mug", "kettle"])
        #expect(keys.map(\.occurrence) == [0, 0, 1])
        let later = ShipmentTimelineLook.keyed([mug, kettle]).map(\.id)
        #expect(later == [keys[1], keys[0]], "a photo keeps its key as the items around it change")
    }

    /// The items were keyed by their place, so taking one out made the view of each photo after it another's: it
    /// dropped the photo it had and loaded the next one's again.
    @Test("Each item's photo keeps its own view as the items before it change, and isn't loaded again")
    func itemsKeepTheirOwnPhotos() async throws {
        let loader = FakeImageLoader(.image)
        func drawn(_ items: [ImageReference]) -> some View {
            ShipmentTimeline(Self.delivered, items: items)
                .frame(width: 360)
                .imageLoader(loader)
        }
        let kettle = Self.items[0]
        let mug = Self.items[1]
        let stage = Stage(drawn([kettle, mug]))
        for _ in 0..<20 where loader.pixelSizes.count < 2 {
            await Task.yield()
            stage.show(drawn([kettle, mug]))
        }
        try #require(loader.pixelSizes.count == 2)
        // The kettle is taken out: the mug's photo stays as it was.
        for _ in 0..<20 {
            await Task.yield()
            stage.show(drawn([mug]))
        }
        #expect(loader.pixelSizes.count == 2, "the mug's photo wasn't loaded again")
        // The same wait sees a load an item does start: a new one's.
        let teapot = ImageReference(id: "teapot")
        for _ in 0..<20 where loader.pixelSizes.count == 2 {
            await Task.yield()
            stage.show(drawn([mug, teapot]))
        }
        #expect(loader.pixelSizes.count == 3)
    }

    @Test("Help is named \"Need help?\"; a tap runs the app's action and is written at info")
    func help() {
        #expect(String(localized: ShipmentTimelineLook.helpTitle) == "Need help?")
        let log = ComponentLog()
        var asked = 0
        ShipmentTimelineLook.help(events: ShipmentTimelineEvents(log: log.log)) { asked += 1 }
        #expect(asked == 1)
        #expect(log.written == [Written(.info, "helpTapped")])
        #expect(log.sink.entries.allSatisfy { $0.category == ShipmentTimelineEvents.category })
    }

    @Test("VoiceOver reads the arrival as a heading, the problem's banner, then the stages as the timeline's history")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(in: Self.timeline(Self.attempted))
        #expect(applied.contains(ShipmentTimelineLook.arrivalAccessibility))
        #expect(applied.contains(Banner<EmptyView>.accessibility), "the problem's banner, its parts its own")
        #expect(applied.contains(Banner<EmptyView>.wordsAccessibility), "its words read as one")
        #expect(applied.contains(StatusTimelineLook.accessibility))
        #expect(ShipmentTimelineLook.arrivalAccessibility.traits == .isHeader)
        let quiet = AppliedAccessibilityReading.values(in: Self.timeline(Self.delivered, onHelp: nil))
        #expect(quiet.contains(StatusTimelineLook.accessibility))
        #expect(!quiet.contains(Banner<EmptyView>.wordsAccessibility), "no problem, no banner")
    }

    @Test("Drawing it again writes nothing more while no problem shows")
    func silentWithoutProblem() {
        let log = ComponentLog()
        let stage = Stage(Self.timeline(Self.delivered).log(log.log))
        stage.show(Self.timeline(Self.delivered).log(log.log))
        let own = log.sink.entries.filter { $0.category == ShipmentTimelineEvents.category }.map { Written($0) }
        #expect(own == [Written(.notice, "shown stage=3 status=complete")], "only that it showed")
    }

    @Test(
        "The arrival starts at the leading edge, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: ShipmentTimeline(
                Self.attempted,
                arrival: ComponentDirection.probe(ComponentDirection.red),
                items: Self.items
            )
            .frame(width: 360),
            family: family,
            direction: direction
        )
    }

    @Test(
        "The arrival in each script shows whole, wrapping at the largest sizes",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { arrival in
            ShipmentTimeline(Self.attempted, arrival: arrival, items: Self.items) {}
        }
    }

    @Test("Its card's padding, its spacing and its items' side come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = ShipmentTimelineMetrics(ShipmentTimelineTokens(), in: theme)
        #expect(standard.padding == theme.spacing.medium)
        #expect(standard.spacing == theme.spacing.medium)
        #expect(standard.itemSide == theme.sizes.controlSide(.regular))
        let custom = ShipmentTimelineMetrics(ShipmentTimelineTokens(padding: 10, spacing: 6, itemSide: 40), in: theme)
        #expect(custom.padding == TokenSafety.length((10 * theme.density.scale).rounded()))
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(custom.itemSide == TokenSafety.length((40 * theme.density.scale).rounded()))
        let merged = ShipmentTimelineTokens(padding: 10).overridden(by: ShipmentTimelineTokens(spacing: 6))
        #expect(merged == ShipmentTimelineTokens(padding: 10, spacing: 6))
    }
}

extension ShipmentTimelineTests {
    /// Arrivals were told apart by the problem's words, and SwiftUI found a key with a number unequal to the same key
    /// built again, so a problem the app built again as it drew could be announced again at every drawing.
    @Test("A problem is told by its stage, never its words, so one the app builds again is never a new arrival")
    func rebuiltProblem() {
        let day = Self.date
        let ways: [(String, () -> Text)] = [
            ("a key", { Text("Delivery attempted") }),
            ("a key with a number", { Text("Delayed by \(3) days") }),
            ("words joined", { Text(verbatim: "Delayed until ") + Text(day, format: .dateTime.day().month()) }),
            ("a date", { Text(day, style: .date) }),
            ("attributed words", { Text(AttributedString("Address not found")) }),
            ("a resource", { Text(LocalizedStringResource("Held at customs")) })
        ]
        for (way, words) in ways {
            var arrivals = ShipmentTimelineLook.ProblemArrivals()
            arrivals.shows(ShipmentTimelineLook.Problem(index: 1, words: words()))
            #expect(!arrivals.isArrival(ShipmentTimelineLook.Problem(index: 1, words: words())), "\(way)")
        }
        var arrivals = ShipmentTimelineLook.ProblemArrivals()
        arrivals.shows(ShipmentTimelineLook.problem(in: Self.attempted))
        let reworded = ShipmentTimelineLook.Problem(index: 1, words: Text(verbatim: "Delivery attempted twice"))
        #expect(!arrivals.isArrival(reworded), "new words at its stage show in its banner")
        func attempted() -> [ShipmentStage] {
            Self.attempted.map { stage in
                ShipmentStage(stage.step, exception: stage.exception.map { _ in Text("Delayed by \(3) days") })
            }
        }
        let log = ComponentLog()
        let stage = Stage(Self.timeline(Self.outForDelivery).log(log.log))
        stage.show(Self.timeline(attempted()).log(log.log))
        stage.show(Self.timeline(attempted()).log(log.log))
        let announced = log.sink.entries.filter { entry in
            entry.category == BannerEvents.category && entry.message.hasPrefix("announced")
        }
        #expect(announced.count == 1, "as it arrived, and not again as it's drawn again")
        #expect(Self.own(log).filter { $0.level == .warning }.count == 1, "its problem written once")
    }

    /// The tracking was drawn straight on the screen, where the catalogue draws it on a card.
    @Test("It's drawn on the theme's card: the space above its parts shows the card's colour")
    func card() throws {
        let look = SurfaceLook(SurfaceRequest(role: .card), in: Theme.solid, appearance: .light)
        guard case .color(let card)? = look.fill else {
            Issue.record("The solid theme's card has a colour of its own")
            return
        }
        let view = ShipmentTimeline(Self.delivered, arrival: Text(verbatim: "Delivered"))
            .frame(width: 360)
            .theme(.solid)
            .environment(\.colorScheme, .light)
        let pixels = try #require(OffscreenDrawing.image(of: view, scale: 2).flatMap(Pixels.init))
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let padding = ShipmentTimelineMetrics(ShipmentTimelineTokens(), in: theme).padding
        // At 2 pixels to the point, the middle of the padding is as many pixels down as the padding has points.
        #expect(pixels.shows(card, column: pixels.width / 2, row: Int(padding)))
    }
}
