import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PollCardTests {
    typealias Written = LogCoverageTests.Written
    private typealias Look = PollCardLook

    static let question = Text(verbatim: "Where shall we meet?")
    static let open = [
        PollOption(id: "station", title: Text(verbatim: "The station")),
        PollOption(id: "cafe", title: Text(verbatim: "The café"))
    ]
    static let voted = [
        PollOption(id: "station", title: Text(verbatim: "The station"), voteCount: 3, isChosen: true),
        PollOption(id: "cafe", title: Text(verbatim: "The café"), voteCount: 1)
    ]
    static let vote: (PollOption.ID) -> Void = { _ in }

    @Test("Under the question it says how many may be chosen, one or one or more, or that the poll has closed")
    func instruction() {
        #expect(String(localized: Look.instruction(allowsMultiple: false, isClosed: false)) == "Select one")
        #expect(String(localized: Look.instruction(allowsMultiple: true, isClosed: false)) == "Select one or more")
        #expect(String(localized: Look.instruction(allowsMultiple: true, isClosed: true)) == "Poll closed")
    }

    @Test("The results show once any option has its votes, and View Votes only then, where the app offers it")
    func results() {
        #expect(!Look.showsResults(Self.open))
        #expect(Look.showsResults(Self.voted))
        #expect(Look.offersVotes(Self.voted, canView: true))
        #expect(!Look.offersVotes(Self.voted, canView: false))
        #expect(!Look.offersVotes(Self.open, canView: true))
    }

    @Test("A tap votes for an option, or takes the person's vote back, written at info with the option's place alone")
    func votes() {
        let log = ComponentLog()
        let events = PollCardEvents(log: log.log)
        var tapped: [PollOption.ID] = []
        Look.tap(Self.voted[1], index: 1, events: events) { tapped.append($0) }
        Look.tap(Self.voted[0], index: 0, events: events) { tapped.append($0) }
        #expect(tapped == ["cafe", "station"])
        #expect(log.written == [Written(.info, "voted index=1"), Written(.info, "unvoted index=0")])
    }

    @Test("View Votes runs the app's action, written at info")
    func viewVotes() {
        let log = ComponentLog()
        var viewed = 0
        Look.viewVotes(events: PollCardEvents(log: log.log)) { viewed += 1 }
        #expect(viewed == 1)
        #expect(log.written == [Written(.info, "viewVotesTapped")])
    }

    /// Who voted for the station.
    static let faces = [Avatar("Asha Rao", size: .small), Avatar("Ravi Kumar", size: .small)]

    @Test("The faces of who voted show under an option once its results do, and only where the app gave some")
    func voters() {
        #expect(Look.faces(of: Self.open[0], in: ["station": Self.faces]) == nil, "hidden results hide who voted")
        #expect(Look.faces(of: Self.voted[0], in: ["station": Self.faces])?.count == 2)
        #expect(Look.faces(of: Self.voted[1], in: ["station": Self.faces]) == nil, "none given for the café")
        #expect(Look.faces(of: Self.voted[0], in: ["station": []]) == nil)
    }

    @Test("Drawn with results, VoiceOver reads who voted by name after the option, the rest of its votes counted")
    func votersDrawn() {
        let drawn = DrawnAccessibility(
            PollCard(Self.question, options: Self.voted, total: 4, voters: ["station": Self.faces], onVote: Self.vote)
        )
        // Three votes, two faces: the third is counted.
        let stack = AvatarStackLook.accessibility(names: ["Asha Rao", "Ravi Kumar"], overflow: 1, label: nil)
        #expect(drawn.applied.contains(stack))
        let hidden = DrawnAccessibility(
            PollCard(Self.question, options: Self.open, total: 0, voters: ["station": Self.faces], onVote: Self.vote)
        )
        #expect(!hidden.applied.contains(stack))
    }

    @Test("At the default and the largest text size the faces under their option stay inside a narrow screen",
          arguments: ScriptRenderingTests.textSizes)
    func votersAtLargest(textSize: DynamicTypeSize) throws {
        try ComponentScripts.expectInside(
            PollCard(Self.question, options: Self.voted, total: 4, voters: ["station": Self.faces], onVote: Self.vote),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "With the faces of who voted it draws in each direction, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func votersInEachDirection(family: Theme.Family, direction: LayoutDirection) throws {
        let card = PollCard(Self.question, options: Self.voted, total: 4, voters: ["station": Self.faces],
                            onVote: Self.vote)
            .frame(width: 320)
            .padding(20)
        try ComponentDirection.expectDraws(card, width: 360, height: 320, family: family, direction: direction)
    }

    @Test("It writes whether the results show as it appears and as that changes, never an option's words")
    func resultsLogged() {
        let log = ComponentLog()
        _ = Stage(PollCard(Self.question, options: Self.voted, total: 4, onVote: Self.vote).log(log.log))
        #expect(log.written.contains(Written(.debug, "results shown=true")))
        #expect(!log.written.contains { $0.message.contains("station") || $0.message.contains("café") })
    }

    @Test("VoiceOver hears the question as a group, then each option as its row's own button, results and all")
    func drawn() {
        let open = DrawnAccessibility(PollCard(Self.question, options: Self.open, total: 0, onVote: Self.vote))
        #expect(open.applied.contains(Look.accessibility(question: Self.question)))
        let hidden = AccessibilityWords(
            PollOptionRowLook.accessibility(option: Self.open[0], share: nil, isClosed: false)
        )
        #expect(open.applied.contains { AccessibilityWords($0) == hidden })
        let voted = DrawnAccessibility(PollCard(Self.question, options: Self.voted, total: 4, onVote: Self.vote))
        let shown = AccessibilityWords(
            PollOptionRowLook.accessibility(option: Self.voted[0], share: 0.75, isClosed: false)
        )
        #expect(voted.applied.contains { AccessibilityWords($0) == shown })
    }

    /// Each row's reading had no activation, so no test could vote the way VoiceOver does.
    @Test("Drawn, VoiceOver's activation on an option votes for it through the card, written with its place alone")
    func drawnVote() throws {
        let log = ComponentLog()
        var voted: [PollOption.ID] = []
        let drawn = DrawnAccessibility(
            PollCard(Self.question, options: Self.open, total: 0) { voted.append($0) }
                .frame(width: 320)
                .log(log.log)
        )
        try drawn.activate(named: "The café")
        #expect(voted == ["cafe"])
        #expect(log.written.contains(Written(.info, "voted index=1")))
        #expect(log.written.contains(Written(.info, "tapped index=1")), "the row writes its own tap")
        let closed = DrawnAccessibility(
            PollCard(Self.question, options: Self.voted, total: 4, isClosed: true) { voted.append($0) }
                .frame(width: 320)
        )
        #expect(throws: DrawnAccessibility.Missing.self) { try closed.activate(named: "The café") }
        #expect(voted == ["cafe"], "a closed poll takes no votes")
    }

    @Test(
        "It draws in each direction, in every theme, open and with its results",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let viewVotes = {}
        let both = VStack(spacing: 16) {
            PollCard(Self.question, options: Self.open, total: 0, onVote: Self.vote)
            PollCard(
                Self.question,
                options: Self.voted,
                total: 4,
                allowsMultiple: true,
                onVote: Self.vote,
                onViewVotes: viewVotes
            )
        }
        .frame(width: 320)
        .padding(20)
        try ComponentDirection.expectDraws(both, width: 360, height: 520, family: family, direction: direction)
    }

    @Test("At the largest text size it stays inside a narrow screen", arguments: ScriptRenderingTests.textSizes)
    func largest(textSize: DynamicTypeSize) throws {
        let viewVotes = {}
        try ComponentScripts.expectInside(
            PollCard(Self.question, options: Self.voted, total: 4, isClosed: true, onVote: Self.vote,
                     onViewVotes: viewVotes),
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test("The space between its parts comes from the poll card tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(PollCardSpacing(PollCardTokens(), in: theme).spacing == theme.spacing.small)
        let custom = PollCardSpacing(PollCardTokens(spacing: 6), in: theme)
        #expect(custom.spacing == TokenSafety.length((6 * theme.density.scale).rounded()))
        #expect(PollCardTokens(spacing: 4).overridden(by: PollCardTokens()).spacing == 4)
    }
}
