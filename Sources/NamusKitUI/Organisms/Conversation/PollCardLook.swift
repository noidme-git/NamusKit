import NamusKitCore
import SwiftUI

/// What a poll's card says, when it shows its results and View votes, and what its taps do: pure value code, and the
/// seams its view goes through.
enum PollCardLook {
    /// What may be chosen, under the question: "Select one" or "Select one or more"; "Poll closed" once it has.
    static func instruction(allowsMultiple: Bool, isClosed: Bool) -> LocalizedStringResource {
        if isClosed {
            return LocalizedStringResource(
                "Poll closed",
                bundle: #bundle,
                comment: "Small words under a poll's question once it has closed: no one can vote or change a vote."
            )
        }
        return allowsMultiple
            ? LocalizedStringResource(
                "Select one or more",
                bundle: #bundle,
                comment: "Small words under a poll's question where people may vote for several of its options."
            )
            : LocalizedStringResource(
                "Select one",
                bundle: #bundle,
                comment: "Small words under a poll's question where people vote for one of its options."
            )
    }

    /// The symbol beside the instruction: a checklist where several may be chosen, a check where one, a lock once the
    /// poll has closed.
    static func instructionSymbol(allowsMultiple: Bool, isClosed: Bool) -> String {
        isClosed ? "lock" : allowsMultiple ? "checklist" : "checkmark.circle"
    }

    /// "View votes": the button under a poll's results that shows who voted for what.
    static let viewVotesWords = LocalizedStringResource(
        "View votes",
        bundle: #bundle,
        comment: "The button under a poll's results in a conversation or a group that shows who voted for each option."
    )

    /// Whether the results show: once the app gives any option its votes, as it does once the person has voted or the
    /// poll shows results to everyone.
    static func showsResults(_ options: [PollOption]) -> Bool {
        options.contains { $0.voteCount != nil }
    }

    /// Whether View votes shows: with the results, where the app can show the votes.
    static func offersVotes(_ options: [PollOption], canView: Bool) -> Bool {
        canView && showsResults(options)
    }

    /// What VoiceOver hears of the card: a group named by its question, whose options keep their own words.
    static func accessibility(question: Text) -> ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.given(question)))
    }

    /// What a tap on an option does: writes a vote, or a vote taken back where the person had chosen it, with its
    /// place, then runs the app's `onVote` with the option's identifier.
    static func tap(
        _ option: PollOption,
        index: Int,
        events: PollCardEvents,
        onVote: (PollOption.ID) -> Void
    ) {
        if option.isChosen {
            events.unvoted(index: index)
        } else {
            events.voted(index: index)
        }
        onVote(option.id)
    }

    /// The faces beside `option`: those the app gave for it in `voters`, once its results show; nil while they're
    /// hidden, or where it gave none.
    static func faces(of option: PollOption, in voters: [PollOption.ID: [Avatar]]) -> [Avatar]? {
        guard option.voteCount != nil, let faces = voters[option.id], !faces.isEmpty else { return nil }
        return faces
    }

    /// How an option's row and its faces sit, `spacing` apart: side by side, centred; at the accessibility text sizes,
    /// the faces under the row at its trailing edge, so the row keeps the width for its words.
    static func voterLayout(isAccessibilitySize: Bool, spacing: CGFloat) -> AnyLayout {
        isAccessibilitySize
            ? AnyLayout(VStackLayout(alignment: .trailing, spacing: spacing))
            : AnyLayout(HStackLayout(alignment: .center, spacing: spacing))
    }

    /// What View votes does: writes the tap, then runs the app's `open`.
    static func viewVotes(events: PollCardEvents, open: () -> Void) {
        events.viewVotesTapped()
        open()
    }
}

/// What a poll's card writes to the log, under "ui.poll-card": votes and votes taken back, with the option's place;
/// View votes; and whether the results show. Never the question, an option's words, the votes or who voted.
struct PollCardEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.poll-card"

    /// Events written to `log`, under the card's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person voted for the option at `index`.
    func voted(index: Int) {
        log.info("voted index=\(index)")
    }

    /// A person took back their vote for the option at `index`.
    func unvoted(index: Int) {
        log.info("unvoted index=\(index)")
    }

    /// A person tapped View votes.
    func viewVotesTapped() {
        log.info("viewVotesTapped")
    }

    /// The results show, or don't, as the card appears and as that changes.
    func results(shown: Bool) {
        log.debug("results shown=\(shown)")
    }
}

/// The space between a poll card's parts where it's drawn: the poll card tokens over the theme's, at the density there.
struct PollCardSpacing: Hashable {
    /// The space between the question, the instruction, the options and View votes.
    let spacing: CGFloat

    /// The spacing of a card with `tokens` in `theme`.
    init(_ tokens: PollCardTokens, in theme: ResolvedTheme) {
        spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)
    }
}
