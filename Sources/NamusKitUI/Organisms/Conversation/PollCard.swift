import NamusKitCore
import SwiftUI

/// A poll, as a conversation or a group shows it: its question, what may be chosen, a row for each option, and, once
/// the results show, View votes.
///
/// The app passes the options with their votes once it shows the results, as many polls do only after the person has
/// voted, and the total their shares are of; it records each vote. Each option is a ``PollOptionRow``: a tap votes for
/// it, or takes the vote back where the person had chosen it, and, once the results show, a bar fills to its share.
/// Where the app gives the faces of who voted for an option, an ``AvatarStack`` of the first few shows under its row,
/// at its trailing edge, with its results, counting the rest; so every option's bar is as wide as the card, and their
/// lengths compare on one scale. A closed poll says so under its question and takes no votes. The card has no surface
/// of its own: it draws on the one it sits on, such as a ``Bubble``'s, which the app passes as `surface`, and the
/// cut-outs between the faces are drawn in it.
///
/// ```swift
/// PollCard(Text(poll.question), options: poll.options, total: poll.voterCount,
///          allowsMultiple: poll.allowsSeveral, isClosed: poll.isClosed,
///          voters: poll.voterFaces, on: message.isMine ? .outgoingBubble : .incomingBubble) { id in
///     poll.toggleVote(for: id)
/// } onViewVotes: {
///     showVotes(poll)
/// }
/// ```
///
/// - States: open, with the results hidden or shown; one choice or several; closed, with its results.
/// - Interactions: a tap on an option votes, or takes the vote back; View votes runs `onViewVotes`.
///
/// VoiceOver reads the card as a group named by its question; in it, the instruction, then each option as its row's
/// own button, "Tea, selected, 4 votes, 40 percent", followed by who voted for it where their faces show, then View
/// votes. Every part wraps and grows with Dynamic Type, and
/// mirrors in right-to-left languages. The space between its parts comes from ``PollCardTokens``.
///
/// It writes to the log under "ui.poll-card": at info each vote and each vote taken back, with the option's place, and
/// View votes; at debug whether the results show, as it appears and as that changes. Never the question, an option's
/// words, the votes or who voted. Each row writes its own.
///
/// Don't use it to make results up: pass no votes until the app shows them.
///
/// - Made of: the question in a text role, a `Label` in the ``CaptionLabelStyle``, a ``PollOptionRow`` for each
///   option with an ``AvatarStack`` of who voted for it, and View votes in the ``TextButtonStyle``.
/// - Used by: an app's polls in conversations, groups and communities.
public struct PollCard: View {
    private let question: Text
    private let options: [PollOption]
    private let total: Int
    private let allowsMultiple: Bool
    private let isClosed: Bool
    private let voters: [PollOption.ID: [Avatar]]
    private let surface: SurfaceRole
    private let onVote: (PollOption.ID) -> Void
    private let onViewVotes: (() -> Void)?

    /// Creates a poll's card.
    ///
    /// - Parameters:
    ///   - question: The poll's question.
    ///   - options: Its options, in order, with their votes once the app shows the results.
    ///   - total: What each option's share is of, as the app counts it: every vote, or every voter where people may
    ///     choose several options.
    ///   - allowsMultiple: Whether people may vote for several options; one by default.
    ///   - isClosed: Whether the poll has closed: it shows its results and takes no votes. False by default.
    ///   - voters: The faces of who voted for each option, by its identifier, first first, shown under its row with
    ///     its results; the count past the first few is its votes. None by default.
    ///   - surface: The surface the card sits on, such as ``SurfaceRole/outgoingBubble`` in the person's own bubble,
    ///     which the cut-outs between the faces of who voted are drawn in; the background by default.
    ///   - onVote: What a tap on an option does, given its identifier: vote for it, or take the vote back.
    ///   - onViewVotes: What View votes does, such as showing who voted for what; nil, the default, for no button.
    public init(
        _ question: Text,
        options: [PollOption],
        total: Int,
        allowsMultiple: Bool = false,
        isClosed: Bool = false,
        voters: [PollOption.ID: [Avatar]] = [:],
        on surface: SurfaceRole = .background,
        onVote: @escaping (PollOption.ID) -> Void,
        onViewVotes: (() -> Void)? = nil
    ) {
        self.question = question
        self.options = options
        self.total = total
        self.allowsMultiple = allowsMultiple
        self.isClosed = isClosed
        self.voters = voters
        self.surface = surface
        self.onVote = onVote
        self.onViewVotes = onViewVotes
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The card.
    public var body: some View {
        let spacing = PollCardSpacing(theme.components.pollCard, in: theme).spacing
        let events = PollCardEvents(log: log)
        let showsResults = PollCardLook.showsResults(options)
        VStack(alignment: .leading, spacing: spacing) {
            question
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
            Label {
                Text(PollCardLook.instruction(allowsMultiple: allowsMultiple, isClosed: isClosed))
            } icon: {
                Image(systemName: PollCardLook.instructionSymbol(allowsMultiple: allowsMultiple, isClosed: isClosed))
            }
            .labelStyle(.caption)
            ForEach(Array(options.enumerated()), id: \.element.id) { index, option in
                VStack(alignment: .trailing, spacing: theme.spacing.xSmall) {
                    PollOptionRow(
                        option,
                        total: total,
                        index: index,
                        style: allowsMultiple ? .multiple : .single,
                        isClosed: isClosed
                    ) {
                        PollCardLook.tap(option, index: index, events: events, onVote: onVote)
                    }
                    if let faces = PollCardLook.faces(of: option, in: voters) {
                        AvatarStack(faces, total: option.voteCount, on: surface)
                    }
                }
            }
            if PollCardLook.offersVotes(options, canView: onViewVotes != nil), let onViewVotes {
                Button {
                    PollCardLook.viewVotes(events: events, open: onViewVotes)
                } label: {
                    Text(PollCardLook.viewVotesWords)
                        .frame(maxWidth: .infinity)
                }
                .buttonStyle(TextButtonStyle())
            }
        }
        .viewAccessibility(PollCardLook.accessibility(question: question))
        .holdsControls()
        .onChange(of: showsResults, initial: true) { _, shows in
            events.results(shown: shows)
        }
    }
}

#Preview("Poll card") {
    let options = [
        PollOption(id: "station", title: Text(verbatim: "The station"), voteCount: 3, isChosen: true),
        PollOption(id: "cafe", title: Text(verbatim: "The café"), voteCount: 1)
    ]
    let vote: (PollOption.ID) -> Void = { _ in }
    let viewVotes = {}
    ThemesPreview {
        PollCard(
            Text(verbatim: "Where shall we meet?"),
            options: options,
            total: 4,
            voters: ["station": [Avatar("Asha Rao", size: .small), Avatar("Ravi Kumar", size: .small)]],
            onVote: vote,
            onViewVotes: viewVotes
        )
        .frame(width: 320)
    }
}
