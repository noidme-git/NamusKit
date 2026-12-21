import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct CardStackTests {
    /// A card of the deck: only its identifier.
    struct Card: Identifiable {
        let id: String
    }

    /// What the deck told the app.
    final class Told {
        var swiped: [CardSwipe<String>] = []
        var undone: [CardSwipe<String>] = []
        var needsMore = 0
    }

    static let cards = ["a", "b", "c", "d", "e"].map(Card.init)
    static let directions: [SwipeDirection: SwipeActionBar.Kind] = [.left: .pass, .right: .like, .up: .highlight]

    /// The deck of `cards`, telling `told`, written to `log`.
    static func stack(
        _ cards: [Card] = cards,
        state: CardStackState<String>,
        told: Told,
        log: Log
    ) -> some View {
        CardStack(cards, state: state, directions: directions) { swipe in
            told.swiped.append(swipe)
        } onUndo: { swipe in
            told.undone.append(swipe)
        } onNeedsMore: {
            told.needsMore += 1
        } card: { card in
            Text(verbatim: card.id)
        } empty: {
            Text(verbatim: "No more")
        }
        .log(log)
        .frame(width: 320, height: 480)
    }

    /// The entries the deck wrote, leaving out its parts'.
    private static func stackEntries(_ log: ComponentLog) -> [LogCoverageTests.Written] {
        log.sink.entries.filter { $0.category == CardStackEvents.category }.map(LogCoverageTests.Written.init)
    }

    @Test("The app's swipes take the top card each way, tell the app what they did, and undo brings back one step")
    func appSwipesAndUndoes() {
        let log = ComponentLog()
        let told = Told()
        let state = CardStackState<String>()
        let stage = Stage(Self.stack(state: state, told: told, log: log.log))
        #expect(!state.canUndo)
        state.swipe(.right)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.swiped == [CardSwipe(id: "a", direction: .right, kind: .like)])
        state.perform(.pass)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.swiped.last == CardSwipe(id: "b", direction: .left, kind: .pass))
        #expect(state.canUndo)
        state.perform(.undo)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.undone == [CardSwipe(id: "b", direction: .left, kind: .pass)])
        #expect(!state.canUndo, "one step, by default")
        state.undo()
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.undone.count == 1)
        state.swipe(.up)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.swiped.last == CardSwipe(id: "b", direction: .up, kind: .highlight), "the card undone is on top")
        #expect(Self.stackEntries(log) == [
            LogCoverageTests.Written(.info, "swiped direction=right action=like source=app item=<redacted>"),
            LogCoverageTests.Written(.info, "swiped direction=left action=pass source=app item=<redacted>"),
            LogCoverageTests.Written(.debug, "prefetchRequested remaining=3"),
            LogCoverageTests.Written(.info, "undone item=<redacted>"),
            LogCoverageTests.Written(.warning, "undoUnavailable"),
            LogCoverageTests.Written(.info, "swiped direction=up action=highlight source=app item=<redacted>"),
            LogCoverageTests.Written(.debug, "prefetchRequested remaining=3")
        ])
    }

    @Test("A kind the deck has no direction for, or a swipe with no card left, does nothing")
    func unmappedAndEmpty() {
        let log = ComponentLog()
        let told = Told()
        let state = CardStackState<String>()
        let stage = Stage(Self.stack([], state: state, told: told, log: log.log))
        state.perform(.boost)
        state.swipe(.right)
        stage.show(Self.stack([], state: state, told: told, log: log.log))
        #expect(told.swiped.isEmpty)
        #expect(!state.canUndo)
        #expect(Self.stackEntries(log).isEmpty)
    }

    @Test("Undo goes as many steps as the app allows, and reset forgets every swipe")
    func undoLimitAndReset() {
        let told = Told()
        let log = ComponentLog()
        let state = CardStackState<String>(undoLimit: 2)
        let stage = Stage(Self.stack(state: state, told: told, log: log.log))
        for direction in [SwipeDirection.right, .left, .right] {
            state.swipe(direction)
            stage.show(Self.stack(state: state, told: told, log: log.log))
        }
        state.undo()
        state.undo()
        state.undo()
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.undone.map(\.id) == ["c", "b"], "the latest first, two at most")
        state.swipe(.right)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(state.canUndo)
        state.reset()
        #expect(!state.canUndo)
        state.swipe(.left)
        stage.show(Self.stack(state: state, told: told, log: log.log))
        #expect(told.swiped.last == CardSwipe(id: "a", direction: .left, kind: .pass), "every card back after reset")
    }

    @Test("As the last few cards are left it asks the app for more, and the last swipe is written as emptied")
    func needsMoreAndEmptied() {
        let log = ComponentLog()
        let told = Told()
        let state = CardStackState<String>()
        let two = Array(Self.cards.prefix(2))
        let stage = Stage(Self.stack(two, state: state, told: told, log: log.log))
        state.swipe(.right)
        stage.show(Self.stack(two, state: state, told: told, log: log.log))
        state.swipe(.left)
        stage.show(Self.stack(two, state: state, told: told, log: log.log))
        #expect(told.needsMore == 2)
        #expect(Self.stackEntries(log).filter { $0.level != .info } == [
            LogCoverageTests.Written(.debug, "prefetchRequested remaining=1"),
            LogCoverageTests.Written(.debug, "prefetchRequested remaining=0"),
            LogCoverageTests.Written(.notice, "emptied")
        ])
    }

    @Test("A drag follows the finger in the direction it moves most, and arms past the threshold where the deck goes")
    func drag() {
        let threshold: CGFloat = 100
        let sides: Set<SwipeDirection> = [.left, .right]
        var drag = CardDrag()
        drag = drag.changed(translation: CGSize(width: 40, height: 5), threshold: threshold, directions: sides)
        #expect(drag.phase == .dragging(.right))
        #expect(drag.progress(threshold: threshold) == 0.4)
        drag = drag.changed(translation: CGSize(width: 120, height: 30), threshold: threshold, directions: sides)
        #expect(drag.phase == .armed(.right))
        drag = drag.changed(translation: CGSize(width: -130, height: 0), threshold: threshold, directions: sides)
        #expect(drag.phase == .armed(.left))
        let upward = CGSize(width: 10, height: -150)
        let rising = CardDrag().changed(translation: upward, threshold: threshold, directions: sides)
        #expect(rising.phase == .dragging(nil), "up isn't one of the deck's directions here")
        #expect(rising.progress(threshold: threshold) == 0)
        let downward = CGSize(width: 0, height: 150)
        let down = CardDrag().changed(translation: downward, threshold: threshold, directions: [.up])
        #expect(down.phase == .dragging(nil), "down is never a direction")
        let all = CardDrag().changed(translation: upward, threshold: threshold, directions: [.up])
        #expect(all.phase == .armed(.up))
    }

    @Test("Let go armed, or flung fast the way it's going, the card goes; let go short, it comes back")
    func release() {
        let threshold: CGFloat = 100
        let sides: Set<SwipeDirection> = [.left, .right]
        func dragged(_ width: CGFloat, _ height: CGFloat) -> CardDrag {
            let translation = CGSize(width: width, height: height)
            return CardDrag().changed(translation: translation, threshold: threshold, directions: sides)
        }
        let armed = dragged(110, 0)
        #expect(armed.released(predictedEnd: CGSize(width: 110, height: 0), threshold: threshold) == .right)
        let short = dragged(50, 0)
        #expect(short.released(predictedEnd: CGSize(width: 260, height: 0), threshold: threshold) == .right, "flung")
        #expect(short.released(predictedEnd: CGSize(width: 150, height: 0), threshold: threshold) == nil)
        #expect(short.released(predictedEnd: CGSize(width: -300, height: 0), threshold: threshold) == nil)
        let sideways = dragged(0, -50)
        #expect(sideways.released(predictedEnd: CGSize(width: 0, height: -400), threshold: threshold) == nil)
    }

    @Test("The threshold is a quarter of the card's width, never less than a swipe's")
    func threshold() {
        #expect(CardStackMetrics.threshold(width: 400) == 100)
        #expect(CardStackMetrics.threshold(width: 100) == EdgeSwipeMetrics.threshold)
    }

    @Test(
        "Directions stay physical in right-to-left languages: the card moves the way the finger went",
        arguments: LayoutDirection.allCases
    )
    func physicalDirections(direction: LayoutDirection) throws {
        let right = CardStackLook.offset(of: CGSize(width: 40, height: 0), layoutDirection: direction)
        let square = Color.red.frame(width: 20, height: 20).offset(x: right.width)
        let strip = square.frame(width: 200, height: 20).environment(\.layoutDirection, direction)
        let image = try #require(OffscreenDrawing.image(of: strip))
        let pixels = try #require(Pixels(image))
        let scale = CGFloat(image.width) / 200
        let columns = (0..<pixels.width).filter { column in
            (0..<pixels.height).contains { row in pixels.colour(column: column, row: row).alpha > 0 }
        }
        let first = try #require(columns.first)
        let last = try #require(columns.last)
        #expect(abs(CGFloat(first + last + 1) / 2 / scale - 140) <= 1, "moved right of the middle")
        #expect(CardStackLook.stampAlignment(for: .right, layoutDirection: direction) == (
            direction == .leftToRight ? .topLeading : .topTrailing
        ), "a like's stamp at the card's left, where the drag uncovers it")
    }

    @Test("Under reduced motion a card leaving fades where it is; otherwise it carries on off the deck its way")
    func departure() {
        let size = CGSize(width: 300, height: 400)
        let flies = CardStackLook.departure(.left, from: CGSize(width: -120, height: 10), size: size, fades: false)
        #expect(flies.offset.width < -size.width)
        #expect(flies.opacity == 1)
        let rising = CardStackLook.departure(.up, from: .zero, size: size, fades: false)
        #expect(rising.offset.height < -size.height)
        let fades = CardStackLook.departure(.left, from: CGSize(width: -120, height: 10), size: size, fades: true)
        #expect(fades.offset == CGSize(width: -120, height: 10))
        #expect(fades.opacity == 0)
    }

    @Test("A stamp names what letting go does, in its kind's tone: a like's success, a pass's danger")
    func stamps() {
        #expect(CardStackLook.stampTone(of: .like) == .success)
        #expect(CardStackLook.stampTone(of: .pass) == .danger)
        #expect(CardStackLook.stampTone(of: .highlight) == .accent)
        let custom = SwipeActionBar.Kind.custom(id: "x", systemImage: "flag", title: Text(verbatim: "X"))
        #expect(CardStackLook.stampTone(of: custom) == .accent)
    }

    @Test("VoiceOver reads the deck as one element, its top card, with the deck's actions by name, and skips the rest")
    func accessibility() throws {
        let deck = CardStackLook.deckAccessibility(directions: Self.directions, hasCard: true, canUndo: false)
        #expect(deck.element == .combined)
        #expect(deck.actions.map(\.name.spokenEnglish) == ["Pass", "Like", "Highlight"])
        let undoable = CardStackLook.deckAccessibility(directions: Self.directions, hasCard: true, canUndo: true)
        #expect(undoable.actions.map(\.name.spokenEnglish) == ["Pass", "Like", "Highlight", "Undo"])
        let emptied = CardStackLook.deckAccessibility(directions: Self.directions, hasCard: false, canUndo: true)
        #expect(emptied.isHidden && emptied.actions.isEmpty, "with no card, the app's empty view reads")
        #expect(emptied.element == deck.element, "the same kind of element, so the deck keeps its identity")
        #expect(CardStackLook.cardAccessibility(.top) == ViewAccessibility(), "the deck reads the top card's words")
        #expect(CardStackLook.cardAccessibility(.behind).isHidden)
        let told = Told()
        let state = CardStackState<String>()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.stack(state: state, told: told, log: log.log))
        #expect(drawn.applied.contains(deck))
        #expect(drawn.applied.contains(CardStackLook.cardAccessibility(.behind)))
        try drawn.performAction(named: "Like")
        #expect(told.swiped == [CardSwipe(id: "a", direction: .right, kind: .like)])
        #expect(Self.stackEntries(log) == [
            LogCoverageTests.Written(.info, "swiped direction=right action=like source=accessibility item=<redacted>")
        ])
    }

    @Test("The empty slot shows once no card is left")
    func empty() {
        #expect(CardStackLook.visible([Card(id: "a"), Card(id: "b")], hiding: ["a"]).map(\.id) == ["b"])
        #expect(CardStackLook.visible([Card(id: "a")], hiding: ["a"]).isEmpty)
    }

    @Test("Its stamp's inset comes from its tokens, over the theme's")
    func metrics() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(CardStackMetrics(CardStackTokens(), in: theme).stampPadding == theme.spacing.large)
        let custom = CardStackMetrics(CardStackTokens(stampPadding: 4), in: theme)
        #expect(custom.stampPadding == TokenSafety.length((4 * theme.density.scale).rounded()))
    }
}

/// The deck's drag log and its drawing.
extension CardStackTests {
    @Test("A drag writes when it starts and each way it arms; let go short, it writes the card's return")
    func dragLog() {
        let log = ComponentLog()
        let events = CardStackEvents(log: log.log)
        let threshold: CGFloat = 100
        let sides: Set<SwipeDirection> = [.left, .right]
        var drag = CardDrag()
        for width in [CGFloat(30), 60, 120, 130, -110, 40] {
            let translation = CGSize(width: width, height: 0)
            let next = drag.changed(translation: translation, threshold: threshold, directions: sides)
            CardStackLook.writeChange(from: drag, to: next, events: events)
            drag = next
        }
        let end = CGSize(width: 40, height: 0)
        #expect(CardStackLook.release(drag, predictedEnd: end, threshold: threshold, events: events) == nil)
        #expect(CardStackLook.release(CardDrag(), predictedEnd: .zero, threshold: threshold, events: events) == nil)
        #expect(log.written == [
            LogCoverageTests.Written(.debug, "dragBegan"),
            LogCoverageTests.Written(.debug, "thresholdCrossed direction=right"),
            LogCoverageTests.Written(.debug, "thresholdCrossed direction=left"),
            LogCoverageTests.Written(.debug, "returned")
        ], "a tap that never moved returns nothing")
    }

    @Test(
        "It draws inside its frame in every theme and direction, with cards and once empty",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func drawn(family: Theme.Family, direction: LayoutDirection) throws {
        for cards in [Self.cards, []] {
            let deck = CardStack(cards, state: CardStackState<String>(), directions: Self.directions) { _ in
            } card: { card in
                Text(verbatim: card.id)
            } empty: {
                Text(verbatim: "No more")
            }
            // Room round the deck for the shadow the elevated family gives the cards' surface.
            let framed = deck.padding(20)
            try ComponentDirection.expectDraws(framed, width: 340, height: 460, family: family, direction: direction)
        }
    }
}
