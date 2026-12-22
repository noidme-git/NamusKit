import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A deck of ten profiles: its filters, its swipes and their undo, today's highlights and a boost as their real
/// allowances, the deck running out and its last swipe undone, VoiceOver's actions on the top card, what it writes,
/// and its drawing in both directions and at the largest text size.
@MainActor
struct DiscoveryPageTests {
    private let now = SamplePeople.moment

    private static func swipe(_ id: String, _ kind: SwipeActionBar.Kind) -> CardSwipe<String> {
        let direction: SwipeDirection = switch kind {
        case .like: .right
        case .highlight: .up
        default: .left
        }
        return CardSwipe(id: id, direction: direction, kind: kind)
    }

    @Test("The deck deals all ten profiles; each filter narrows it to the people it names")
    func filters() {
        var deck = DiscoveryDeck(.deck, now: now)
        #expect(deck.profiles.map(\.id) == SamplePeople.everyone.map(\.id))
        deck.filters = ["onlineNow"]
        #expect(deck.profiles.map(\.id) == ["u102", "u105", "u109"])
        deck.filters = ["newHere"]
        #expect(deck.profiles.map(\.id) == ["u102", "u107"])
        deck.filters = ["nearby"]
        #expect(deck.profiles.map(\.id) == ["u102", "u103", "u105", "u106"])
        deck.filters = ["verified"]
        #expect(deck.profiles.count == 9, "everyone but the one with nothing checked")
        deck.filters = ["onlineNow", "nearby"]
        #expect(deck.profiles.map(\.id) == ["u102", "u105"], "filters narrow together")
    }

    @Test("A highlight takes one of today's, and undoing it gives it back; other swipes take none")
    func highlights() {
        var deck = DiscoveryDeck(.deck, now: now)
        #expect(deck.highlights.shownRemaining == 2)
        let highlight = Self.swipe("u101", .highlight)
        deck.record(highlight)
        #expect(deck.highlights.shownRemaining == 1)
        deck.takeBack(highlight)
        #expect(deck.highlights.shownRemaining == 2)
        deck.record(Self.swipe("u101", .pass))
        deck.record(Self.swipe("u102", .like))
        #expect(deck.highlights.shownRemaining == 2)
    }

    @Test("Swipes go left to pass, right to like and up to highlight, and up means nothing once highlights run out")
    func directions() {
        #expect(DiscoveryDeck(.deck, now: now).directions == [.left: .pass, .right: .like, .up: .highlight])
        let spent = DiscoveryDeck(.noHighlights, now: now)
        #expect(spent.directions == [.left: .pass, .right: .like])
        let highlight = spent.actions(canUndo: false, at: now).first { $0.kind == .highlight }
        #expect(highlight?.isEnabled == false)
        #expect(highlight?.quota == spent.highlights)
    }

    @Test("The bar offers undo only after a swipe, and a boost only while none runs, with the share of it left")
    func bar() {
        let deck = DiscoveryDeck(.deck, now: now)
        #expect(deck.actions(canUndo: false, at: now).map(\.kind) == [.pass, .undo, .highlight, .like, .boost])
        #expect(deck.actions(canUndo: false, at: now).first { $0.kind == .undo }?.isEnabled == false)
        #expect(deck.actions(canUndo: true, at: now).first { $0.kind == .undo }?.isEnabled == true)
        #expect(deck.actions(canUndo: false, at: now).first { $0.kind == .boost }?.isEnabled == true)

        let boosted = DiscoveryDeck(.boosted, now: now)
        let boost = boosted.actions(canUndo: false, at: now).first { $0.kind == .boost }
        #expect(boost?.isEnabled == false)
        #expect(boost?.effectProgress == 0.6)

        var boosting = deck
        boosting.boost(at: now)
        #expect(boosting.boostProgress(at: now) == 1)
        #expect(boosting.boosts.isExhausted)
        boosting.boost(at: now)
        #expect(boosting.boostProgress(at: now) == 1, "a boost that runs isn't started again")
    }

    /// A boost was timed from the moment the page opened: started later, its ring stayed full, and it never ended.
    @Test("A boost runs for half an hour from the moment it's started, its share left draining, then ends")
    func boostRuns() {
        var deck = DiscoveryDeck(.deck, now: now)
        let started = now.addingTimeInterval(20 * 60)
        deck.boost(at: started)
        #expect(deck.boostProgress(at: started) == 1)
        #expect(deck.boostProgress(at: started.addingTimeInterval(15 * 60)) == 0.5)
        let ends = started.addingTimeInterval(DiscoveryDeck.boostLength)
        #expect(deck.isBoosting(at: ends.addingTimeInterval(-1)))
        #expect(!deck.isBoosting(at: ends))
        #expect(deck.boostProgress(at: ends) == nil)
        let boost = deck.actions(canUndo: false, at: ends).first { $0.kind == .boost }
        #expect(boost?.effectProgress == nil, "an ended boost draws no ring")
        #expect(boost?.isEnabled == false, "the week's one boost is spent")
    }

    @Test("The bar is drawn again each minute counted back from a running boost's end and at its end, else only once")
    func barSchedule() {
        let idle = DiscoveryDeck(.deck, now: now)
        #expect(Array(idle.schedule.entries(from: now, mode: .normal)) == [now])
        var deck = idle
        deck.boost(at: now)
        let entries = Array(deck.schedule.entries(from: now, mode: .normal))
        #expect(entries.count == 31, "as it shows, each of the 29 whole minutes between, and the end")
        #expect(Array(entries.prefix(2)) == [now, now.addingTimeInterval(60)])
        #expect(entries.last == now.addingTimeInterval(DiscoveryDeck.boostLength))
    }

    /// The boost was timed from the moment the page opened, so a boost whose time had run out still drew its ring, full
    /// or as the page opened, and its button stayed off for good.
    @Test("The page draws a boost's ring at the moment it's drawn, so a boost that has run its time shows none")
    func boostDrawnAtTheMoment() {
        // Opened 20 minutes ago, with the boost 18 minutes from its end: it has ended since.
        let opened = Date.now.addingTimeInterval(-20 * 60)
        let boosts = DiscoveryDeck(.boosted, now: opened).boosts
        let applied = AppliedAccessibilityReading.values(
            in: DiscoveryPage(state: .boosted, now: opened).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(SwipeActionBarLook.buttonAccessibility(quota: boosts, effectProgress: nil)))
        #expect(!applied.contains(SwipeActionBarLook.buttonAccessibility(quota: boosts, effectProgress: 0.6)))
    }

    @Test("Once every profile is swiped the deck is empty, and undoing the last brings it back")
    func runsOut() {
        var deck = DiscoveryDeck(.deck, now: now)
        let swipes = SamplePeople.everyone.map { Self.swipe($0.id, .pass) }
        for swipe in swipes {
            #expect(deck.phase == .loaded)
            deck.record(swipe)
        }
        #expect(deck.phase == .empty)
        deck.takeBack(swipes[9])
        #expect(deck.phase == .loaded)
        #expect(DiscoveryDeck(.empty, now: now).phase == .empty)
        var narrowed = DiscoveryDeck(.deck, now: now)
        narrowed.filters = ["newHere"]
        narrowed.record(Self.swipe("u102", .like))
        narrowed.record(Self.swipe("u107", .pass))
        #expect(narrowed.phase == .empty, "everyone the filters let through is swiped")
        narrowed.filters = []
        #expect(narrowed.phase == .loaded)
    }

    @Test("Once the last profile is swiped the empty state offers Undo, which shows the deck again until it's undone")
    func lastSwipeUndone() {
        var deck = DiscoveryDeck(.deck, now: now)
        let swipes = SamplePeople.everyone.map { Self.swipe($0.id, .pass) }
        for swipe in swipes {
            deck.record(swipe)
        }
        #expect(deck.phase == .empty)
        #expect(deck.emptyActions(canUndo: true) == [.undo])
        #expect(deck.emptyActions(canUndo: false).isEmpty)
        deck.bringBack()
        #expect(deck.phase == .loaded, "the deck shows again, to bring the profile back")
        deck.takeBack(swipes[9])
        #expect(!deck.isBringingBack)
        #expect(deck.phase == .loaded)
        deck.record(swipes[9])
        #expect(deck.phase == .empty, "swiped again, the deck is empty again")

        var narrowed = DiscoveryDeck(.deck, now: now)
        narrowed.filters = ["newHere"]
        narrowed.record(Self.swipe("u102", .like))
        narrowed.record(Self.swipe("u107", .pass))
        #expect(narrowed.emptyActions(canUndo: true) == [.undo, .clearFilters])
        #expect(narrowed.emptyActions(canUndo: false) == [.clearFilters])
        var unswiped = DiscoveryDeck(.deck, now: now)
        unswiped.bringBack()
        #expect(!unswiped.isBringingBack, "nothing to bring back before a swipe")
    }

    @Test("The deck just emptied offers Undo in its empty state, as its bar did")
    func emptyStateUndo() {
        let words = WebsiteGallery.shownWords(in: DiscoveryPage(state: .empty, now: now).body)
        #expect(words.contains("Undo"))
        #expect(words.contains("You've seen everyone for now"))
    }

    @Test("The undo state opens one pass in, ready to bring that profile back")
    func undoState() {
        let deck = DiscoveryDeck(.undo, now: now)
        #expect(deck.swipes == [Self.swipe("u101", .pass)])
        #expect(CardStackState(swipes: deck.swipes).canUndo)
        #expect(!CardStackState(swipes: DiscoveryDeck(.deck, now: now).swipes).canUndo)
    }

    @Test(
        "VoiceOver's actions on the top card swipe it, and in the undo state bring the last one back",
        arguments: [false, true]
    )
    func voiceOverSwipes(reducesMotion: Bool) throws {
        func drawn(_ state: DiscoveryState, _ log: ComponentLog) -> DrawnAccessibility {
            DrawnAccessibility(
                NavigationStack { DiscoveryPage(state: state, now: now) }
                    .forcingAccessibility(reducesMotion ? .reducesMotion : [])
                    .frame(width: PageChecks.width, height: PageChecks.height)
                    .log(log.log)
            )
        }
        func swipes(_ log: ComponentLog) -> [LogCoverageTests.Written] {
            PageChecks.written(log.sink.entries, in: CardStackEvents.category).filter { $0.level == .info }
        }
        let fresh = ComponentLog()
        try drawn(.deck, fresh).performAction(named: "Like")
        #expect(swipes(fresh) == [
            LogCoverageTests.Written(.info, "swiped direction=right action=like source=accessibility item=<redacted>")
        ])
        let oneIn = ComponentLog()
        try drawn(.undo, oneIn).performAction(named: "Undo")
        #expect(swipes(oneIn) == [LogCoverageTests.Written(.info, "undone item=<redacted>")])
    }

    @Test("Each state is drawn under its template's phase, and nothing written carries a person's words", arguments: [
        (DiscoveryState.deck, "appeared phase=loaded"),
        (.undo, "appeared phase=loaded"),
        (.boosted, "appeared phase=loaded"),
        (.noHighlights, "appeared phase=loaded"),
        (.empty, "appeared phase=empty"),
        (.offline, "appeared phase=offline"),
        (.failed, "appeared phase=failed"),
        (.loading, "appeared phase=loading")
    ])
    func states(state: DiscoveryState, appeared: String) {
        let entries = PageChecks.entries(of: NavigationStack { DiscoveryPage(state: state, now: now) })
        let written = PageChecks.written(entries, in: DiscoveryTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, appeared))
        PageChecks.expectNothingPrivate(in: entries, hiding: PageChecks.peopleWords)
    }

    @Test(
        "Each state draws inside a phone's screen, left to right and right to left",
        arguments: DiscoveryState.allCases
    )
    func draws(state: DiscoveryState) throws {
        try PageChecks.expectDraws(DiscoveryPage(state: state, now: now))
    }

    @Test("At the largest text size the deck still draws inside a phone's screen, in both directions")
    func largestText() throws {
        try PageChecks.expectDraws(
            DiscoveryPage(state: .deck, now: now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the top card with the deck's actions, then the bar's buttons with the allowances left")
    func accessibility() {
        let deck = DiscoveryDeck(.deck, now: now)
        let applied = AppliedAccessibilityReading.values(
            in: DiscoveryPage(state: .deck, now: now).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        let top = CardStackLook.deckAccessibility(directions: deck.directions, hasCard: true, canUndo: false)
        #expect(applied.contains(top))
        #expect(applied.contains(SwipeActionBarLook.buttonAccessibility(quota: deck.highlights, effectProgress: nil)))
        #expect(applied.contains(ProfileCardLook.accessibility(canExpand: true)))
    }
}
