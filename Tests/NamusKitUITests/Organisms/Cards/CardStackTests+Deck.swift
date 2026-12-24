import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The deck VoiceOver stays on, and the cards it draws as they leave.
///
/// An off-screen drawing ends a card's flight at no set update, so the drawn tests look at the update a swipe makes, as
/// the next card comes in under the top one, and not at when the card leaving is gone.
extension CardStackTests {
    /// What the cards drawn saw, first first: the ids of those that appeared, each time one did, so a card that appears
    /// again, starting over as a picture it loads would, shows twice; and the cards still drawn as their swipe came.
    final class Appearances {
        var ids: [String] = []
        var sawTheirSwipe: [String] = []
    }

    /// A card that writes down each time it appears, and its swipe where it's still drawn to see it.
    struct AppearingCard: View {
        let id: String
        let state: CardStackState<String>
        let appearances: Appearances

        var body: some View {
            Text(verbatim: id)
                .onAppear { appearances.ids.append(id) }
                .onChange(of: state.hiddenIDs.contains(id)) { _, isSwiped in
                    if isSwiped { appearances.sawTheirSwipe.append(id) }
                }
        }
    }

    /// A deck of cards that write down what they see. Where `takesOutSwiped`, its app takes each card out of its items
    /// as it's told of the swipe, as an app that never undoes might.
    struct WatchedDeck: View {
        @State var cards: [Card]
        let state: CardStackState<String>
        let appearances: Appearances
        let takesOutSwiped: Bool

        var body: some View {
            CardStack(cards, state: state, directions: CardStackTests.directions) { swipe in
                if takesOutSwiped { cards.removeAll { $0.id == swipe.id } }
            } card: { card in
                AppearingCard(id: card.id, state: state, appearances: appearances)
            } empty: {
                Text(verbatim: "No more")
            }
            .frame(width: 320, height: 480)
        }
    }

    /// What the cards of a drawn ``WatchedDeck`` saw as VoiceOver's "Like" swiped the top one, by the update that drew
    /// the next card under the new top one.
    static func swipeWatched(takesOutSwiped: Bool) async throws -> Appearances {
        let state = CardStackState<String>()
        let appearances = Appearances()
        let drawn = DrawnAccessibility(
            WatchedDeck(cards: cards, state: state, appearances: appearances, takesOutSwiped: takesOutSwiped)
        )
        try drawn.performAction(named: "Like")
        for _ in 0..<20 where !appearances.ids.contains("c") {
            await Task.yield()
            drawn.redraw()
        }
        try #require(appearances.ids.contains("c"), "the swipe's update drew the next card under the top one")
        return appearances
    }

    /// The card leaving was a copy, rebuilt from the app's items: it started over as it left, as a carousel back on
    /// its first page or a picture loading again would.
    @Test("A card is the same view from the deck to its way off, so what it holds stays as it was")
    func keepsItsState() async throws {
        let appearances = try await Self.swipeWatched(takesOutSwiped: false)
        #expect(appearances.ids.filter { $0 == "a" }.count == 1, "the card leaving appeared once: \(appearances.ids)")
        #expect(appearances.ids.filter { $0 == "b" }.count == 1, "the card under it, now on top, too")
        #expect(appearances.sawTheirSwipe == ["a"], "the card that was on top is the one leaving")
    }

    /// The card leaving was found in the app's items, so one the app took out on its swipe vanished at once, and its
    /// departure was kept for good. A departure draws its own card (``drawnCards()``), and goes once its flight ends.
    @Test("A card the app takes out as it's swiped is still drawn as the swipe comes through, leaving")
    func removedCardLeaves() async throws {
        let appearances = try await Self.swipeWatched(takesOutSwiped: true)
        #expect(appearances.sawTheirSwipe == ["a"], "the card the app took out was still drawn to see its swipe")
        #expect(appearances.ids.filter { $0 == "a" }.count == 1, "as the same view: \(appearances.ids)")
    }

    @Test("After an action by name VoiceOver hears what it did, in the kit's words; the app's own swipes say nothing")
    func announces() async throws {
        let heard = HeardAnnouncements()
        let told = Told()
        let state = CardStackState<String>()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(
            Self.stack(state: state, told: told, log: log.log)
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
        )
        try drawn.performAction(named: "Like")
        #expect(heard.words == ["Like"])
        let undoable = CardStackLook.deckAccessibility(directions: Self.directions, hasCard: true, canUndo: true)
        for _ in 0..<20 where !drawn.applied.contains(undoable) {
            await Task.yield()
            drawn.redraw()
        }
        try drawn.performAction(named: "Undo")
        #expect(heard.words == ["Like", "Undo"])
        #expect(told.undone == [CardSwipe(id: "a", direction: .right, kind: .like)])
        state.swipe(.left)
        for _ in 0..<20 where told.swiped.count < 2 {
            await Task.yield()
            drawn.redraw()
        }
        #expect(told.swiped.last == CardSwipe(id: "a", direction: .left, kind: .pass))
        #expect(heard.words == ["Like", "Undo"], "the app's button says what it does itself")
    }

    @Test("The deck draws the card under the top one, the top one, then those leaving, each once")
    func drawnCards() {
        let flight = { (id: Int) in CardFlight(id: id, direction: .right, start: .zero, stamp: nil) }
        let leaving = [
            CardDeparture(item: Card(id: "x"), flight: flight(1)),
            CardDeparture(item: Card(id: "a"), flight: flight(2)),
            CardDeparture(item: Card(id: "x"), flight: flight(3))
        ]
        let drawn = CardStackLook.drawn([Card(id: "a"), Card(id: "b"), Card(id: "c")], leaving: leaving)
        #expect(drawn.map(\.id) == ["b", "a", "x"], "a card back on the deck draws there; one gone twice, once")
        #expect(drawn.map(\.place) == [.behind, .top, .leaving(flight(3))], "its latest way off")
        #expect(CardStackLook.drawn([Card](), leaving: []).isEmpty)
    }

    /// The card leaving drew no stamp: the stamp a drag armed vanished the moment the finger let go.
    @Test("A card let go keeps the stamp it showed as it leaves; a card swiped without a drag shows none")
    func leavingStamp() {
        let threshold: CGFloat = 100
        let armed = CardDrag().changed(
            translation: CGSize(width: 140, height: 0),
            threshold: threshold,
            directions: Set(Self.directions.keys)
        )
        let stamp = CardStackLook.stamp(.top, drag: armed, threshold: threshold, directions: Self.directions)
        #expect(stamp == CardStamp(direction: .right, kind: .like, progress: 1))
        let letGo = CardFlight(id: 1, direction: .right, start: armed.translation, stamp: stamp)
        #expect(CardStackLook.stamp(.leaving(letGo), drag: CardDrag(), threshold: threshold, directions: [:]) == stamp)
        let swiped = CardFlight(id: 2, direction: .left, start: .zero, stamp: nil)
        #expect(CardStackLook.stamp(.leaving(swiped), drag: armed, threshold: threshold, directions: [:]) == nil)
        #expect(CardStackLook.stamp(.behind, drag: armed, threshold: threshold, directions: Self.directions) == nil)
    }
}
