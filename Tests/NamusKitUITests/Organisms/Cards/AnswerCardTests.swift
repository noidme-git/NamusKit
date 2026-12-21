import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct AnswerCardTests {
    typealias Written = LogCoverageTests.Written
    typealias Look = AnswerCardLook

    static let question = Text(verbatim: "The way to win me over")
    static let answer = Text(verbatim: "Cook me dinner, then let me choose the film")

    static func card(isLiked: Bool? = false, canComment: Bool = true) -> some View {
        AnswerCard(
            Self.question,
            answer: Self.answer,
            isLiked: isLiked.map { .constant($0) },
            onComment: canComment ? {} : nil
        )
        .frame(width: 360)
    }

    @Test("A tap on the heart likes the answer or takes the like back, written at info before the app's binding has it")
    func like() {
        let log = ComponentLog()
        let isLiked = HeldValue(false)
        let liked = Look.liked(isLiked.binding, events: AnswerCardEvents(log: log.log))
        liked.wrappedValue = true
        #expect(isLiked.value)
        liked.wrappedValue = false
        #expect(!isLiked.value)
        #expect(log.written == [Written(.info, "likeToggled isOn=true"), Written(.info, "likeToggled isOn=false")])
    }

    @Test("Comment runs the app's action, written at info")
    func comment() {
        let log = ComponentLog()
        var comments = 0
        Look.comment(events: AnswerCardEvents(log: log.log)) { comments += 1 }
        #expect(comments == 1)
        #expect(log.written == [Written(.info, "commentTapped")])
    }

    @Test("Like is the kit's one word for a like, which the swipe bar says too; Comment is keyed, as it's also a noun")
    func words() {
        #expect(String(localized: KitWords.like) == "Like")
        #expect(SwipeActionBarLook.title(of: .like) == Text(KitWords.like))
        #expect(String(localized: Look.commentWords) == "Comment")
        #expect(Look.commentWords.key == "answer-card.comment")
    }

    @Test("VoiceOver reads the question as a heading, the answer, Comment, then the heart, selected while liked")
    func accessibility() throws {
        let applied = AppliedAccessibilityReading.values(in: Self.card(isLiked: true))
        #expect(applied.contains(Look.questionAccessibility(Self.question)))
        #expect(Look.questionAccessibility(Self.question).traits.contains(.isHeader))
        #expect(applied.contains(Look.cardAccessibility))
        #expect(Look.cardAccessibility.element == .container, "the answer and the controls keep their own elements")
        #expect(applied.contains(SymbolToggleLook.accessibility(isOn: true)))
        #expect(applied.contains { AccessibilityWords($0).label == "Comment" })
        let notLiked = AppliedAccessibilityReading.values(in: Self.card(isLiked: false))
        #expect(notLiked.contains(SymbolToggleLook.accessibility(isOn: false)))
        // Comment, then the heart, in the order they're laid out at the trailing edge, so read in that order.
        let comment = try #require(applied.firstIndex { AccessibilityWords($0).label == "Comment" })
        let heart = try #require(applied.firstIndex(of: SymbolToggleLook.accessibility(isOn: true)))
        #expect(comment < heart)
    }

    @Test("The heart's tone is the answer card tokens', set on the theme or on a part of the app, else the accent")
    func likeTone() {
        #expect(Look.likeTone(in: ResolvedTheme(theme: .solid, settings: .standard)) == .accent)
        let themed = Theme(components: Theme.Components(answerCard: AnswerCardTokens(likeTone: .danger)))
        #expect(Look.likeTone(in: ResolvedTheme(theme: themed, settings: .standard)) == .danger)
        // A part of the app's, as componentTokens(_:_:) sets it, over the theme's.
        var environment = EnvironmentValues()
        environment.theme = themed
        environment.componentOverrides = Theme.Components(answerCard: AnswerCardTokens(likeTone: .success))
        #expect(Look.likeTone(in: environment.resolvedTheme) == .success)
        // An override that leaves the tone out keeps the one under it.
        #expect(AnswerCardTokens(likeTone: .danger).overridden(by: AnswerCardTokens()).likeTone == .danger)
    }

    @Test("Without a binding there's no heart, and without an action no Comment button")
    func optionalControls() {
        let bare = AppliedAccessibilityReading.values(in: Self.card(isLiked: nil, canComment: false))
        #expect(!bare.contains { $0.traits.contains(.isToggle) })
        #expect(!bare.contains { AccessibilityWords($0).label == "Comment" })
        #expect(bare.contains(Look.questionAccessibility(Self.question)))
    }

    @Test("It writes nothing as it's drawn: only a like and a comment, which people do")
    func silentWhileDrawn() {
        let log = ComponentLog()
        _ = Stage(Self.card(isLiked: true).log(log.log))
        #expect(log.written.isEmpty)
    }

    @Test(
        "The question and the app's answer start at the leading edge, in every theme and in either direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func directions(family: Theme.Family, direction: LayoutDirection) throws {
        let card = AnswerCard(ComponentDirection.probe(ComponentDirection.red), isLiked: .constant(true)) {
            ComponentDirection.probe(ComponentDirection.blue, squares: 5)
        } onComment: {}
            .frame(width: 360)
        try ComponentDirection.expect(
            ComponentDirection.red,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
        try ComponentDirection.expect(
            ComponentDirection.blue,
            isLeading: true,
            in: card,
            family: family,
            direction: direction
        )
        // Room round the card for the shadow the elevated family gives it.
        try ComponentDirection.expectDraws(
            Self.card(isLiked: true).padding(20),
            width: 400,
            height: 260,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A question in each script shows whole on a narrow phone, at the default size and the largest",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            AnswerCard(title, answer: Self.answer, isLiked: .constant(false)) {}
        }
    }

    @Test(
        "The question, the answer, the heart and Comment stay inside the card on a narrow phone, up to the largest",
        arguments: ScriptRenderingTests.textSizes
    )
    func largest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            AnswerCard(Self.question, answer: Self.answer, isLiked: .constant(true)) {},
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }
}
