import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A tip on the theme's card, tested through the card the style draws for each tip, fed plain values. When a tip
/// shows is TipKit's to decide, from the app's rules and the app's datastore, so no test here makes a datastore.
@MainActor
struct TipCardStyleTests {
    /// A card for a tip with these parts.
    static func card(
        id: String = "starring-tip",
        image: Image? = Image(systemName: "star"),
        title: Text? = Text(verbatim: "Star a message"),
        message: Text? = Text(verbatim: "Starred messages stay at the top of the chat."),
        actions: [TipCardStyle.Action] = [],
        close: @escaping @MainActor () -> Void = {}
    ) -> TipCardStyle.Card {
        TipCardStyle.Card(tipID: id, image: image, title: title, message: message, actions: actions, close: close)
    }

    /// An action that does nothing, titled `title`.
    static func action(_ title: Text = Text(verbatim: "Learn more")) -> TipCardStyle.Action {
        TipCardStyle.Action(id: "learn-more", title: title) {}
    }

    @Test("An action's button writes its place among the tip's actions, at info, then runs the tip's own action")
    func action() {
        let log = ComponentLog()
        let ran = Ran()
        let action = TipCardStyle.Action(id: "learn-more", title: Text(verbatim: "Learn more")) {
            ran.times += 1
            ran.entriesBefore = log.sink.entries.count
        }
        TipCardStyle.Card.perform(action, at: 1, events: TipCardEvents(log: log.log))
        #expect(ran.times == 1)
        #expect(ran.entriesBefore == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "actionTapped index=1")])
        #expect(log.sink.entries.allSatisfy { $0.category == "ui.tip" })
    }

    @Test("The close button writes that a person closed the tip, at info, then runs what closes it")
    func close() {
        let log = ComponentLog()
        let ran = Ran()
        TipCardStyle.Card.close({
            ran.times += 1
            ran.entriesBefore = log.sink.entries.count
        }, events: TipCardEvents(log: log.log))
        #expect(ran.times == 1)
        #expect(ran.entriesBefore == 1)
        #expect(log.written == [LogCoverageTests.Written(.info, "dismissed")])
    }

    /// A tip's identifier is the app's, and can say what a person has been doing, so the log only redacts it.
    @Test("A tip writes that it showed, at debug, once a tip, with its identifier redacted and none of its words")
    func shown() {
        let log = ComponentLog()
        let appText = LogCoverageTests.appText
        func card(id: String) -> some View {
            Self.card(
                id: id,
                image: Image(systemName: appText),
                title: Text(verbatim: appText),
                message: Text(verbatim: appText),
                actions: [Self.action(Text(verbatim: appText))]
            )
            .log(log.log)
        }
        let stage = Stage(card(id: appText))
        stage.show(card(id: appText))
        stage.show(card(id: "next " + appText))
        let tip = log.sink.entries.filter { $0.category == TipCardEvents.category }.map(LogCoverageTests.Written.init)
        #expect(tip == [
            LogCoverageTests.Written(.debug, "shown id=<redacted>"),
            LogCoverageTests.Written(.debug, "shown id=<redacted>")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains(appText) })
    }

    /// A label on the group would be read as focus entered it, and then the title: the title twice.
    @Test("VoiceOver reads a tip as a group with no label of its own: its title and message as one, then its buttons")
    func reading() throws {
        let group = TipCardStyle.Card.accessibility
        #expect(group.element == .container)
        #expect(group.label == .own)
        #expect(!group.isHidden)
        let words = TipCardStyle.Card.wordsAccessibility
        #expect(words.element == .combined)
        #expect(words.label == .own)
        let applied = AppliedAccessibilityReading.values(in: Self.card(actions: [Self.action()]))
        #expect(applied.contains(group))
        let wordsAt = try #require(applied.firstIndex(of: words))
        let closeAt = try #require(applied.firstIndex { !$0.inputLabels.isEmpty })
        #expect(wordsAt < closeAt)
    }

    @Test("The close button is named Close, and Voice Control answers to Dismiss too, in the kit's words")
    func closeNames() {
        let applied = AppliedAccessibilityReading.values(in: Self.card())
        let names = applied.map(\.inputLabels).first { !$0.isEmpty } ?? []
        let spoken = names.map { words in
            if case .given(let text) = words { text.spokenWords } else { words.english }
        }
        #expect(spoken == ["Close", "Dismiss"])
    }

    @Test("Its image is decoration, which VoiceOver skips, as the title says what it means")
    func imageIsDecoration() {
        func hiddenParts(image: Image?) -> Int {
            AppliedAccessibilityReading.values(in: Self.card(image: image)).filter(\.isHidden).count
        }
        #expect(hiddenParts(image: Image(systemName: "star")) == hiddenParts(image: nil) + 1)
    }

    @Test(
        "Its image sits before its words, and over them at accessibility text sizes, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func imageReflows(family: Theme.Family, direction: LayoutDirection) throws {
        let image = try ComponentDirection.probeImage(ComponentDirection.blue)
        func card(at textSize: DynamicTypeSize) -> some View {
            Self.card(image: image, title: ComponentDirection.probe(ComponentDirection.red), message: nil)
                .frame(width: 300)
                .environment(\.dynamicTypeSize, textSize)
        }
        func placement(at textSize: DynamicTypeSize) throws -> PartPlacement {
            try PartPlacement.of(
                ComponentDirection.red,
                against: ComponentDirection.blue,
                in: try ComponentDirection.draw(card(at: textSize), in: family, direction: direction),
                direction: direction,
                tolerance: PartPlacement.textTolerance
            )
        }
        let beside = try placement(at: .large)
        #expect(beside == .after, "\(family), \(direction): \(beside)")
        // Stacked, the words' ink starts a glyph's side bearing in from the image's edge, more than a text's tolerance
        // in a heavy title, so the image is checked to be over the words and on their leading side.
        let stacked = try placement(at: .accessibility1)
        let isOver = if case .below = stacked { true } else { false }
        #expect(isOver, "\(family), \(direction): \(stacked)")
        try ComponentDirection.expect(
            ComponentDirection.blue,
            before: ComponentDirection.red,
            in: card(at: .accessibility1),
            family: family,
            direction: direction
        )
    }

    /// A tip's image was sized by a font, which sizes a symbol but not a picture: a picture drew at its own size, so a
    /// large one made the card as tall as itself and squeezed the words beside it.
    @Test(
        "A picture as a tip's image takes a symbol's room, a square the size of title 2 type, on the title's line",
        arguments: ComponentDirection.directions
    )
    func pictureTakesASymbolsRoom(direction: LayoutDirection) throws {
        let side: CGFloat = 200
        let picture = Image(size: CGSize(width: side, height: side)) { context in
            context.fill(
                Path(CGRect(x: 0, y: 0, width: side, height: side)),
                with: .color(Color(ComponentDirection.blue))
            )
        }
        func drawn(_ image: Image) throws -> Pixels {
            let card = Self.card(image: image, title: ComponentDirection.probe(ComponentDirection.red), message: nil)
            return try ComponentDirection.draw(card.frame(width: 300), in: .solid, direction: direction)
        }
        let large = try drawn(picture)
        let small = try drawn(try ComponentDirection.probeImage(ComponentDirection.blue))
        #expect(large.height == small.height, "\(direction): \(large.height) and \(small.height) pixels tall")
        // Two pixels a point; the picture's edge rows mix with the card's colour.
        let square = Int(Typography.pointSize(of: .title2) * 2)
        let pictureRows = large.rows(showing: ComponentDirection.blue)
        #expect(abs(pictureRows.count - square) <= 2, "\(direction): \(pictureRows.count) rows, not \(square)")
        let placement = try PartPlacement.of(
            ComponentDirection.red,
            against: ComponentDirection.blue,
            in: large,
            direction: direction,
            tolerance: PartPlacement.textTolerance
        )
        #expect(placement == .after, "\(direction): \(placement)")
        let close = large.rows(showing: Theme.solid.palette(for: .light).accent.text)
        let title = large.rows(showing: ComponentDirection.red)
        #expect(!Set(close).isDisjoint(with: title), "\(direction): the close button left the title's line")
    }

    @Test(
        "Its message sits under its title and its actions under its words, at the leading edge, in VoiceOver's order",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func wordsThenActions(family: Theme.Family, direction: LayoutDirection) throws {
        func placement(of card: TipCardStyle.Card) throws -> PartPlacement {
            try PartPlacement.of(
                ComponentDirection.blue,
                against: ComponentDirection.red,
                in: try ComponentDirection.draw(card.frame(width: 300), in: family, direction: direction),
                direction: direction,
                tolerance: PartPlacement.textTolerance
            )
        }
        let title = ComponentDirection.probe(ComponentDirection.red, squares: 4)
        let message = try placement(of: Self.card(
            image: nil,
            title: title,
            message: ComponentDirection.probe(ComponentDirection.blue)
        ))
        #expect(message == .below(.leading), "\(family), \(direction): \(message)")
        let action = try placement(of: Self.card(
            image: nil,
            title: title,
            message: nil,
            actions: [Self.action(ComponentDirection.probe(ComponentDirection.blue))]
        ))
        #expect(action == .below(.leading), "\(family), \(direction): \(action)")
    }

    /// The card is the theme's: a few points inside its leading edge, halfway down, it's what the theme's card surface
    /// draws there, and its title and message are in the palette's text colours, which read on every surface.
    @Test(
        "A tip is drawn on the theme's card surface, its words in the palette's text colours",
        arguments: Theme.Family.allCases
    )
    func themedCard(family: Theme.Family) throws {
        let palette = family.theme.palette(for: .light)
        let tip = try ComponentDirection.draw(
            Self.card(image: nil).frame(width: 240),
            in: family,
            direction: .leftToRight
        )
        let surface = try ComponentDirection.draw(
            Color.clear.frame(width: 240, height: 80).surface(.card),
            in: family,
            direction: .leftToRight
        )
        let inside = tip.colour(column: (8 + 4) * 2, row: tip.height / 2)
        let card = surface.colour(column: (8 + 4) * 2, row: surface.height / 2)
        #expect(inside.alpha == card.alpha, "\(family)")
        if card.alpha == 255 {
            #expect(inside.colour.isClose(to: card.colour), "\(family): \(inside.colour) on \(card.colour)")
        }
        #expect(tip.count(of: palette.primaryText, inColumns: 0..<tip.width) > 0, "\(family)")
        #expect(tip.count(of: palette.secondaryText, inColumns: 0..<tip.width) > 0, "\(family)")
    }

    @Test(
        "A title in Hindi, Tamil and Telugu shows whole on the card, at every text size, on a narrow phone",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            Self.card(title: title, actions: [Self.action()])
        }
    }
}

/// How often a test's action ran, and how many log entries were written before it last did.
@MainActor
private final class Ran {
    var times = 0
    var entriesBefore = 0
}
