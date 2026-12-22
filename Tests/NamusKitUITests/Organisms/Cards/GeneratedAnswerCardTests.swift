import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// What the app's actions on a generated answer were asked, as the tests stand in for the app.
@MainActor
final class GeneratedAnswerActions {
    /// The actions run, by name, first first.
    private(set) var ran: [String] = []

    /// Notes that `name` ran.
    func run(_ name: String) {
        ran.append(name)
    }

    /// The app's two ratings, each noting itself when chosen.
    var feedback: [MenuAction] {
        [
            MenuAction(id: "up", String("Helpful"), systemImage: "hand.thumbsup") { self.run("up") },
            MenuAction(id: "down", String("Not helpful"), systemImage: "hand.thumbsdown") { self.run("down") }
        ]
    }

    /// The same two ratings in words alone, as an app gives them without symbols.
    var wordsFeedback: [MenuAction] {
        [
            MenuAction(id: "up", String("Helpful")) { self.run("up") },
            MenuAction(id: "down", String("Not helpful")) { self.run("down") }
        ]
    }
}

@MainActor
struct GeneratedAnswerCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = GeneratedAnswerCardLook

    /// The app's disclosure, which comes first.
    static let disclosure = Highlight(Text(verbatim: "AI-generated"), systemImage: "sparkles")

    /// Every phase, each with the app's words.
    static let phases: [GeneratedAnswerPhase] = [
        .generating,
        .streaming(Text(verbatim: "Trail shoes with a deep tread")),
        .done(Text(verbatim: "Trail shoes with a deep tread grip best on wet rock.")),
        .failed(Text(verbatim: "No answer this time")),
        .failed(nil)
    ]

    /// A card in `phase`, whose actions note themselves in `actions`, rated up, as wide as a phone.
    static func card(
        _ phase: GeneratedAnswerPhase,
        actions: GeneratedAnswerActions = GeneratedAnswerActions(),
        canRetry: Bool = true
    ) -> some View {
        GeneratedAnswerCard(
            disclosure: disclosure,
            phase: phase,
            feedback: actions.feedback,
            chosenFeedback: "up",
            onRetry: canRetry ? { actions.run("retry") } : nil
        ) {
            Text(verbatim: "Trail running shoes")
        }
        .frame(width: 360)
    }

    @Test("Each phase has a name of the kit's own for the log, never the app's words")
    func names() {
        #expect(Self.phases.map(\.kind.name) == ["generating", "streaming", "done", "failed", "failed"])
    }

    @Test("The disclosure comes first; citations and ratings once it's done; a failure without words draws nothing")
    func parts() {
        #expect(Self.phases.map { Look.parts(of: $0, canRetry: true, hasFeedback: true) } == [
            [.disclosure, .placeholder],
            [.disclosure, .answer],
            [.disclosure, .answer, .citations, .feedback],
            [.disclosure, .failure, .retry],
            []
        ])
        let unrated = Look.parts(of: Self.phases[2], canRetry: true, hasFeedback: false)
        #expect(unrated == [.disclosure, .answer, .citations])
        #expect(Look.parts(of: Self.phases[3], canRetry: false, hasFeedback: true) == [.disclosure, .failure])
    }

    /// Moving VoiceOver as each word arrives read the answer again and again; a card that appears done kept nobody
    /// waiting. And the answer took VoiceOver from wherever it was, such as the results under the card, so people who
    /// had moved on lost their place there.
    @Test("VoiceOver follows people on the waiting part to the words, then the answer once done; never from elsewhere")
    func focus() {
        #expect(Look.movesFocus(from: .generating, to: .done, wasFocused: true))
        #expect(Look.movesFocus(from: .streaming, to: .done, wasFocused: true))
        #expect(Look.movesFocus(from: .generating, to: .streaming, wasFocused: true), "the placeholder it was on went")
        #expect(!Look.movesFocus(from: .generating, to: .done, wasFocused: false), "VoiceOver was elsewhere")
        #expect(!Look.movesFocus(from: .streaming, to: .done, wasFocused: false), "VoiceOver was elsewhere")
        #expect(!Look.movesFocus(from: .generating, to: .streaming, wasFocused: false), "VoiceOver was elsewhere")
        #expect(!Look.movesFocus(from: nil, to: .done, wasFocused: true), "it appeared done")
        #expect(!Look.movesFocus(from: .streaming, to: .failed, wasFocused: true))
    }

    @Test("While it streams, the answer's value is In progress; done, it has none")
    func streaming() {
        #expect(AccessibilityWords(Look.answerAccessibility(isStreaming: true)).value == "In progress")
        #expect(AccessibilityWords(Look.answerAccessibility(isStreaming: false)).value == nil)
    }

    @Test("The rating chosen is drawn on its quiet surface and read as selected; the others are their symbols alone")
    func chosen() {
        #expect(Look.feedbackStyle(isChosen: true) == .secondary)
        #expect(Look.feedbackStyle(isChosen: false) == .borderless)
        #expect(Look.feedbackAccessibility(isChosen: true).traits == .isSelected)
        #expect(Look.feedbackAccessibility(isChosen: false).traits == [])
    }

    @Test("A phase shown is written at debug by its name; never the app's words")
    func phaseWritten() {
        let log = ComponentLog()
        let events = GeneratedAnswerCardEvents(log: log.log)
        for phase in Self.phases.prefix(4) {
            Look.shown(phase.kind, events: events)
        }
        #expect(log.written == [
            Written(.debug, "phase name=generating"),
            Written(.debug, "phase name=streaming"),
            Written(.debug, "phase name=done"),
            Written(.debug, "phase name=failed")
        ])
    }

    @Test("A rating runs the app's action, written first by its place; one the app took away runs nothing")
    func rate() {
        let log = ComponentLog()
        let events = GeneratedAnswerCardEvents(log: log.log)
        let actions = GeneratedAnswerActions()
        Look.rate("down", in: actions.feedback, events: events)
        Look.rate("gone", in: actions.feedback, events: events)
        Look.retry(events: events) { actions.run("retry") }
        #expect(actions.ran == ["down", "retry"])
        #expect(log.written == [Written(.info, "rated index=1"), Written(.info, "retried")])
    }

    @Test("Drawn, each rating is a button named by the app; the chosen one is selected; choosing one runs it")
    func drawn() throws {
        let actions = GeneratedAnswerActions()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.card(Self.phases[2], actions: actions).log(log.log))
        let names = drawn.applied.compactMap { $0.label.words?.spokenEnglish }
        #expect(names.contains("Helpful") && names.contains("Not helpful"))
        #expect(drawn.applied.contains { $0.traits == .isSelected }, "the rating chosen")
        try drawn.activate(named: "Not helpful")
        #expect(actions.ran == ["down"])
        let own = log.sink.entries.filter { $0.category == GeneratedAnswerCardEvents.category }.map(Written.init)
        #expect(own.contains(Written(.info, "rated index=1")))
    }

    /// A rating the app gave no symbol drew in words alike, chosen or not: only VoiceOver heard which was chosen.
    @Test("A rating in words is selected once chosen, and choosing one runs it once, written by its place")
    func wordsRating() throws {
        let actions = GeneratedAnswerActions()
        let log = ComponentLog()
        let drawn = DrawnAccessibility(Self.wordsCard(actions: actions, chosen: "up").log(log.log))
        let rating = { (name: String) in drawn.applied.first { $0.label.words?.spokenEnglish == name } }
        #expect(rating("Helpful")?.traits.contains(.isSelected) == true, "the rating chosen")
        #expect(rating("Not helpful")?.traits.contains(.isSelected) == false)
        try drawn.activate(named: "Not helpful")
        #expect(actions.ran == ["down"], "run once")
        let own = log.sink.entries.filter { $0.category == GeneratedAnswerCardEvents.category }.map(Written.init)
        #expect(own.filter { $0.message.hasPrefix("rated") } == [Written(.info, "rated index=1")])
    }

    @Test("A rating in words shows it's chosen by its shape, the quiet surface a chosen symbol has, not by words alone")
    func wordsRatingDrawn() throws {
        #expect(Look.wordsFeedbackEmphasis(isChosen: true) == .quietSurface)
        #expect(Look.wordsFeedbackEmphasis(isChosen: false) == .words)
        let chosen = try ScriptDrawing.draw(Self.wordsCard(chosen: "up"), textSize: .large)
        let unchosen = try ScriptDrawing.draw(Self.wordsCard(chosen: nil), textSize: .large)
        #expect(ScriptDrawing.differ(chosen, unchosen), "a sighted person sees which rating they gave")
    }

    /// A card with no words to show drew nothing, and its phase's handlers went with it: the failure the log is for was
    /// never written, whether the card appeared failed or turned so.
    @Test("A failure without words is written, as the card appears so and as it turns so from streaming")
    func failureWithoutWordsWritten() {
        func written(_ log: ComponentLog) -> [Written] {
            log.sink.entries.filter { $0.category == GeneratedAnswerCardEvents.category }.map(Written.init)
        }
        let appeared = ComponentLog()
        _ = Stage(Self.card(.failed(nil)).log(appeared.log))
        #expect(written(appeared) == [Written(.debug, "phase name=failed")])
        let turned = ComponentLog()
        let stage = Stage(Self.card(Self.phases[1]).log(turned.log))
        stage.show(Self.card(.failed(nil)).log(turned.log))
        #expect(written(turned) == [Written(.debug, "phase name=streaming"), Written(.debug, "phase name=failed")])
    }

    /// A card done, its ratings in words alone, `chosen` the one chosen, whose actions note themselves in `actions`.
    static func wordsCard(
        actions: GeneratedAnswerActions = GeneratedAnswerActions(),
        chosen: MenuAction.ID?
    ) -> some View {
        GeneratedAnswerCard(
            disclosure: disclosure,
            phase: phases[2],
            feedback: actions.wordsFeedback,
            chosenFeedback: chosen
        )
        .frame(width: 360)
    }

    @Test("Generating and streaming show no ratings yet")
    func noRatingsYet() {
        for phase in Self.phases.prefix(2) {
            let names = AppliedAccessibilityReading.values(in: Self.card(phase)).compactMap {
                $0.label.words?.spokenEnglish
            }
            #expect(!names.contains("Helpful"))
        }
        let streaming = AppliedAccessibilityReading.values(in: Self.card(Self.phases[1]))
        #expect(streaming.contains { AccessibilityWords($0).value == "In progress" })
    }

    @Test("A failure with the app's words offers Try Again where the app can try again, and runs it")
    func failure() throws {
        let actions = GeneratedAnswerActions()
        let drawn = DrawnAccessibility(Self.card(Self.phases[3], actions: actions))
        try drawn.activate(named: "Try Again")
        #expect(actions.ran == ["retry"])
        let without = AppliedAccessibilityReading.values(in: Self.card(Self.phases[3], canRetry: false))
        #expect(!without.contains { $0.label.words?.spokenEnglish == "Try Again" })
    }

    @Test("A failure without words draws nothing, so nothing shows above the results")
    func nothing() {
        #expect(AppliedAccessibilityReading.values(in: Self.card(.failed(nil))).isEmpty)
    }

    @Test(
        "It draws whole in every theme and phase, from the leading edge in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        for phase in Self.phases.prefix(4) {
            try ComponentDirection.expectDraws(
                Self.card(phase).padding(20),
                width: 400,
                height: 520,
                family: family,
                direction: direction
            )
        }
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        let actions = GeneratedAnswerActions()
        for phase in Self.phases.prefix(4) {
            try ComponentScripts.expectInside(
                GeneratedAnswerCard(
                    disclosure: Self.disclosure,
                    phase: phase,
                    feedback: actions.feedback,
                    onRetry: {},
                    citations: { Text(verbatim: "Trail running shoes") }
                ),
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        }
    }
}
