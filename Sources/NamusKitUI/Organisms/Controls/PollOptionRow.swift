import NamusKitCore
import SwiftUI

/// One choice in a poll: a row people tap to vote, and, once the results show, a bar of its share of the votes.
///
/// A ``SelectionMark`` leads the row, round where people choose one option and square where they may choose several,
/// filled for the option the person chose, so the choice shows by its shape as well as its colour. While the app hides
/// the results, as many polls do until the person has voted, the row is the option's words alone. Once they show, the
/// words sit over a bar filled to the option's share of `total`, with its votes and its percentage beside them: the
/// app counts and decides when to show; the kit only divides. Results shown before anyone has voted, a total of 0,
/// read "0 votes, 0%". A closed poll still shows its results, and no longer takes taps. The bars' tones and the
/// spacing come from ``PollOptionRowTokens``. Each tap plays the theme's selection haptic, as the person votes or
/// changes the vote; a change the app makes to the choice, such as a vote it takes back, plays none.
/// The words are in the body text role, and start, and end, the theme's smallest spacing in from their side of the
/// row, grown with the text, as ``TextMarkRoom`` keeps, with or without the results, so they don't move or change size
/// when the results show.
///
/// ```swift
/// ForEach(Array(poll.options.enumerated()), id: \.element.id) { index, option in
///     PollOptionRow(option, total: poll.voterCount, index: index, style: poll.allowsSeveral ? .multiple : .single) {
///         poll.vote(for: option.id)
///     }
/// }
/// ```
///
/// VoiceOver reads each row as one button: the option's words, selected where it's the person's choice, then, once
/// the results show, its votes and its share, "Tea, selected, 4 votes, 40 percent"; activating it votes, as a tap does,
/// through the same seam, until the poll closes. Voice Control answers to its words, and it takes the keyboard's focus
/// ring. A closed poll's rows are dimmed.
///
/// It writes to the log under "ui.poll-option-row": at info a tap, with the option's place; at debug each change of
/// whether the person chose it. Never the words, the votes or who voted.
///
/// Don't use it to show results the app hasn't decided to show: pass no counts until then. Don't make up a total.
///
/// - Made of: a ``SelectionMark``, the option's words in a text role, and a `Gauge` with ``CapacityGaugeStyle`` whose
///   value's label is the option's count of votes and its percentage. The votes are the kit's own phrase, "4 votes",
///   rather than a ``CountText``: a count with the kit's noun is one string in the kit's catalogue, with a form for
///   each count, so each language puts the number where it reads it; ``CountText`` takes the app's nouns.
/// - Used by: ``PollCard``'s options, and an app's own polls in conversations, groups and communities.
public struct PollOptionRow: View {
    private let option: PollOption
    private let total: Int
    private let index: Int
    private let style: SelectionMark.Style
    private let isClosed: Bool
    private let onTap: () -> Void

    /// Creates a poll option's row.
    ///
    /// - Parameters:
    ///   - option: The option, with its votes once the results show.
    ///   - total: What its share is of, as the app counts it: every vote, or every voter where people may choose
    ///     several options.
    ///   - index: Its place in the poll, from 0: what the log writes.
    ///   - style: Whether people choose one option or several; one by default.
    ///   - isClosed: Whether the poll has closed: the row shows its results and takes no taps. False by default.
    ///   - onTap: What a tap does: vote for the option, or change the vote.
    public init(
        _ option: PollOption,
        total: Int,
        index: Int,
        style: SelectionMark.Style = .single,
        isClosed: Bool = false,
        onTap: @escaping () -> Void
    ) {
        self.option = option
        self.total = total
        self.index = index
        self.style = style
        self.isClosed = isClosed
        self.onTap = onTap
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    /// The person's taps on the row, and VoiceOver's activations of it, each marked with the theme's selection haptic:
    /// a change the app makes to the choice plays none.
    @State private var taps = 0

    /// The row.
    public var body: some View {
        let tokens = theme.components.pollOptionRow
        let share = option.share(of: total)
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        let accessibility = PollOptionRowLook.accessibility(option: option, share: share, isClosed: isClosed)
        Button(action: vote) {
            HStack(spacing: spacing) {
                SelectionMark(isSelected: option.isChosen, style: style)
                Group {
                    if let share, let votes = option.voteCount {
                        Gauge(value: share) {
                            // The words' own role, over the gauge's footnote, so they keep their size as results show.
                            option.title
                                .textRole(PollOptionRowLook.titleRole)
                        } currentValueLabel: {
                            PollOptionRowLook.result(votes: votes, share: share)
                        }
                        .gaugeStyle(.capacity(tone: PollOptionRowLook.tone(isChosen: option.isChosen, tokens: tokens)))
                    } else {
                        option.title
                            .textRole(PollOptionRowLook.titleRole)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .textMarkRoom(CapacityGaugeStyle.textMarkEdges)
                    }
                }
                .textMarkRoom(.bottom)
            }
            .frame(minHeight: theme.density.minimumRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.roundedRectangle(radius: theme.corners.small)))
        .disabled(isClosed)
        .viewAccessibility(accessibility) { (_: PollOptionRowLook.Action) in
            vote()
        }
        .haptic(.selection, trigger: taps)
        .onChange(of: option.isChosen) { _, isChosen in
            PollOptionRowEvents(log: log).chosen(isChosen, index: index)
        }
    }

    /// Writes the tap, then votes, marked with the haptic: what a tap and VoiceOver's activation do.
    private func vote() {
        taps += 1
        PollOptionRowLook.tap(index: index, events: PollOptionRowEvents(log: log), onTap: onTap)
    }
}

/// What a poll option's row shows of its result, what VoiceOver hears of it, and what a tap does.
enum PollOptionRowLook {
    /// What activating the row asks of it.
    enum Action: Hashable, Sendable {
        /// Vote for the option, or change the vote, as a tap does.
        case vote
    }

    /// The text role of the option's words, with or without the results.
    static let titleRole = TextRole.body

    /// The tone of the bar: the tokens' chosen tone for the person's choice, else their tone; the accent unless they
    /// say.
    static func tone(isChosen: Bool, tokens: PollOptionRowTokens) -> Tone {
        (isChosen ? tokens.chosenTone : tokens.tone) ?? .accent
    }

    /// The option's votes and share, "4 votes, 40%", in the reader's locale: the share rounded down, as VoiceOver reads
    /// it, so the two never differ.
    static func result(votes: Int, share: Double) -> Text {
        SpokenList.joined([Text(votesWords(votes)), PercentReading.spokenText(share)]) ?? Text(votesWords(votes))
    }

    /// What VoiceOver hears of the row: one button, the option's words, selected where the person chose it, with its
    /// votes and share as its value once the results show; Voice Control answers to its words. Until the poll closes,
    /// activating it votes, as a tap does.
    static func accessibility(option: PollOption, share: Double?, isClosed: Bool) -> ViewAccessibility {
        let value: ViewAccessibility.Words? = if let share, let votes = option.voteCount {
            .given(result(votes: votes, share: share))
        } else {
            nil
        }
        return ViewAccessibility(
            label: .words(.given(option.title)),
            value: value,
            traits: option.isChosen ? .isSelected : [],
            activation: isClosed ? nil : ViewAccessibility.ActionValue(Action.vote),
            inputLabels: [.given(option.title)]
        )
    }

    /// Writes the tap on the option at `index` to `events`, then votes.
    static func tap(index: Int, events: PollOptionRowEvents, onTap: () -> Void) {
        events.tapped(index: index)
        onTap()
    }

    /// "4 votes": an option's votes.
    static func votesWords(_ votes: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(max(votes, 0)) votes",
            bundle: #bundle,
            comment: """
                How many votes one option in a poll has, shown beside its bar and read by VoiceOver, such as 4 votes. \
                The one form is for a single vote.
                """
        )
    }
}

/// What a poll option's row writes to the log, under "ui.poll-option-row": a tap and each change of the person's
/// choice, with the option's place. Never its words, its votes or who voted.
struct PollOptionRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.poll-option-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the option at `index`.
    func tapped(index: Int) {
        log.info("tapped index=\(index)")
    }

    /// The person's choice of the option at `index` changed, by them or by the app.
    func chosen(_ isChosen: Bool, index: Int) {
        log.debug("chosen isOn=\(isChosen) index=\(index)")
    }
}

#Preview("Poll option row") {
    ThemesPreview {
        VStack(spacing: 0) {
            PollOptionRow(PollOption(id: "tea", title: Text(verbatim: "Tea")), total: 0, index: 0) {}
            PollOptionRow(
                PollOption(id: "tea", title: Text(verbatim: "Tea"), voteCount: 4, isChosen: true),
                total: 10,
                index: 0
            ) {}
            PollOptionRow(
                PollOption(id: "coffee", title: Text(verbatim: "Coffee"), voteCount: 6),
                total: 10,
                index: 1,
                style: .multiple,
                isClosed: true
            ) {}
        }
        .frame(width: 280)
    }
}
