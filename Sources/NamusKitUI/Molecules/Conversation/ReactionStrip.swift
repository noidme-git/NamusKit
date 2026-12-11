import NamusKitCore
import SwiftUI

/// The reactions under an item: one chip for each, with how many gave it, the most given first, the person's own in
/// a tone of its own, and "+2" for the rest once there's no more room.
///
/// ```swift
/// ReactionStrip(message.reactions) { id in
///     showWhoReacted(message, reaction: id)
/// } onShowAll: {
///     showAllReactions(message)
/// }
/// ```
///
/// - States: one reaction or many; the person's own drawn in the accent, a tone that also says it in words to
///   VoiceOver ("including you"), and outlined with Differentiate Without Color; past the most its tokens show (three
///   by default) the rest are counted in one "+2" chip. A count shows beside an emoji from two; a symbol's count always
///   shows. Ties keep the order the app gave. The chips wrap onto another line where they don't fit.
/// - Interactions: a tap on a reaction hands its identifier to `onTap`, where the app shows who reacted or removes the
///   person's own; a tap on "+2" calls `onShowAll`, and without one it isn't a button.
///
/// VoiceOver reads a group named "Reactions", in which each reaction is a button read as its emoji's name or its
/// symbol's words, then its count, "3, including you" for one the person gave; "+2" reads "2 more". Voice Control
/// answers to each by the same words, and each shows the theme's focus ring and takes taps over at least
/// ``HitArea/minimumSize``. It writes to the log under "ui.reaction-strip", at info, each tap, with the reaction's
/// place and whether it's the person's own, and a tap on "+2": never the emoji, the counts or who reacted.
///
/// Don't use it for choosing a reaction: that's ``ReactionPicker``.
///
/// - Made of: a ``Chip`` for each reaction, with a ``CountText`` beside an emoji, wrapped as a ``FlowStack`` wraps.
/// - Used by: an app's message bubbles and posts.
public struct ReactionStrip: View {
    private let reactions: [ReactionSummary]
    private let onTap: (ReactionSummary.ID) -> Void
    private let onShowAll: (() -> Void)?

    /// Creates a reaction strip.
    ///
    /// - Parameters:
    ///   - reactions: The item's reactions, as the app tallied them, in any order; those with no one shown are left
    ///     out.
    ///   - onTap: What a tap on a reaction does, given its identifier.
    ///   - onShowAll: What a tap on "+2" does, such as showing every reaction; nil, the default, makes it a count only.
    public init(
        _ reactions: [ReactionSummary],
        onTap: @escaping (ReactionSummary.ID) -> Void,
        onShowAll: (() -> Void)? = nil
    ) {
        self.reactions = reactions
        self.onTap = onTap
        self.onShowAll = onShowAll
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The strip.
    public var body: some View {
        let tokens = theme.components.reactionStrip
        let shown = ReactionStripLook.arranged(reactions, maximumShown: tokens.resolvedMaximumShown)
        let spacing = tokens.spacing(in: theme)
        FlowLayout(alignment: .leading, spacing: spacing, lineSpacing: spacing) {
            ForEach(Array(shown.reactions.enumerated()), id: \.element.id) { index, reaction in
                Button {
                    Self.tap(reaction, at: index, events: ReactionStripEvents(log: log), onTap: onTap)
                } label: {
                    ReactionChip(reaction: reaction, yoursTone: tokens.resolvedYoursTone)
                }
                .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
                .viewAccessibility(ReactionStripLook.accessibility(of: reaction))
            }
            if shown.overflow > 0 {
                OverflowChip(count: shown.overflow, onShowAll: onShowAll)
            }
        }
        .viewAccessibility(ReactionStripLook.accessibility)
    }

    /// What a tap on a reaction does: writes its place and whether it's the person's own, then hands its identifier to
    /// `onTap`.
    static func tap(
        _ reaction: ReactionSummary,
        at index: Int,
        events: ReactionStripEvents,
        onTap: (ReactionSummary.ID) -> Void
    ) {
        events.tapped(index: index, isYours: reaction.includesYou)
        onTap(reaction.id)
    }
}

/// One reaction's chip: its emoji, with its count from two, or its symbol with its count; the person's own in a tone.
private struct ReactionChip: View {
    let reaction: ReactionSummary
    let yoursTone: Tone

    var body: some View {
        let tone = reaction.includesYou ? yoursTone : nil
        switch reaction.content {
        case .emoji(let emoji):
            Chip(Text(verbatim: emoji), tone: tone) {
                if reaction.shownCount > 1 {
                    CountText(reaction.shownCount, notation: .compact)
                }
            }
        case .symbol(let systemImage, _):
            Chip(ReactionStripLook.count(reaction.shownCount), systemImage: systemImage, tone: tone)
        }
    }
}

/// "+2": the reactions past the room, a button where the app shows them all.
private struct OverflowChip: View {
    let count: Int
    let onShowAll: (() -> Void)?

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let chip = Chip(Text(ReactionStripLook.overflow(count)))
        if let onShowAll {
            Button {
                ReactionStripEvents(log: log).overflowTapped()
                onShowAll()
            } label: {
                chip
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.smallControl))
            .viewAccessibility(ReactionStripLook.overflowAccessibility(count, isButton: true))
        } else {
            chip
                .viewAccessibility(ReactionStripLook.overflowAccessibility(count, isButton: false))
        }
    }
}

/// How a reaction strip orders its reactions and what VoiceOver hears of them: pure value code, which writes nothing
/// to the log.
enum ReactionStripLook {
    /// The reactions a strip shows, and how many more there are.
    struct Arranged: Equatable {
        /// The reactions shown, most given first.
        let reactions: [ReactionSummary]
        /// How many reactions are past the room, counted in one chip.
        let overflow: Int
    }

    /// `reactions` as a strip shows them: those with no one left out, the most given first, ties in the app's order,
    /// and at most `maximumShown`, the rest counted.
    static func arranged(_ reactions: [ReactionSummary], maximumShown: Int) -> Arranged {
        let given = reactions.enumerated()
            .filter { $0.element.shownCount > 0 }
            .sorted { lhs, rhs in
                lhs.element.shownCount != rhs.element.shownCount
                    ? lhs.element.shownCount > rhs.element.shownCount
                    : lhs.offset < rhs.offset
            }
            .map(\.element)
        let limit = max(maximumShown, 1)
        return Arranged(reactions: Array(given.prefix(limit)), overflow: max(given.count - limit, 0))
    }

    /// What VoiceOver hears of a strip: a group named "Reactions", whose reactions keep their own buttons.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(name)))
    }

    /// What VoiceOver hears of a reaction's button: its emoji, which VoiceOver names, or its symbol's words; then its
    /// count, "3, including you" for one the person gave. Voice Control answers to its emoji or words.
    static func accessibility(of reaction: ReactionSummary) -> ViewAccessibility {
        let label: ViewAccessibility.Words = switch reaction.content {
        case .emoji(let emoji): .given(Text(verbatim: emoji))
        case .symbol(_, let title): .given(title)
        }
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(label),
            value: value(count: reaction.shownCount, includesYou: reaction.includesYou),
            inputLabels: [label]
        )
    }

    /// "3", or "3, including you".
    static func value(count: Int, includesYou: Bool) -> ViewAccessibility.Words {
        includesYou
            ? .kit(includingYou(count))
            : .formatted(count, format: IntegerFormatStyle<Int>.number)
    }

    /// What VoiceOver hears of "+2": "2 more", a button where the app shows them all.
    static func overflowAccessibility(_ count: Int, isButton: Bool) -> ViewAccessibility {
        let words = ViewAccessibility.Words.kit(more(count))
        return ViewAccessibility(
            element: .ignoringParts,
            label: .words(words),
            traits: isButton ? .isButton : [],
            inputLabels: isButton ? [words] : []
        )
    }

    /// A symbol reaction's count as it shows.
    static func count(_ count: Int) -> Text {
        Text(count, format: IntegerFormatStyle<Int>.number.notation(.compactName))
    }

    /// "Reactions": the group's name.
    static var name: LocalizedStringResource {
        LocalizedStringResource(
            "Reactions",
            bundle: #bundle,
            comment: "VoiceOver's name for the row of reactions under a message or a post."
        )
    }

    /// "3, including you".
    static func includingYou(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count), including you",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a reaction under a message that the person reading gave too: how many gave it, \
                such as 3, including you. The one form is for the person alone.
                """
        )
    }

    /// "+2", as it shows.
    static func overflow(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "+\(count)",
            bundle: #bundle,
            comment: "The chip after a message's reactions that counts the ones there's no room for, such as +2."
        )
    }

    /// "2 more", as VoiceOver reads it.
    static func more(_ count: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(count) more",
            bundle: #bundle,
            comment: """
                VoiceOver's reading of the chip after a message's reactions that counts the ones there's no room \
                for, such as 2 more. The one form is for a single reaction.
                """
        )
    }
}

/// What a reaction strip writes to the log, under "ui.reaction-strip": each tap on a reaction, with its place and
/// whether it's the person's own, and a tap on "+2". Never the emoji, the counts or who reacted.
struct ReactionStripEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.reaction-strip"

    /// Events written to `log`, under the reaction strip's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the reaction at `index`, from the first shown, which is theirs if `isYours`.
    func tapped(index: Int, isYours: Bool) {
        log.info("tapped index=\(index) isYours=\(isYours)")
    }

    /// A person tapped "+2".
    func overflowTapped() {
        log.info("overflowTapped")
    }
}

#Preview("Reaction strip") {
    ThemesPreview {
        ReactionStrip(
            [
                ReactionSummary(.emoji("👍"), count: 3, includesYou: true),
                ReactionSummary(.emoji("😂"), count: 1),
                ReactionSummary(.symbol(systemImage: "heart.fill", title: Text(verbatim: "Love")), count: 12)
            ],
            onTap: { _ in }
        )
        ReactionStrip(
            ["👍", "😂", "🎉", "😮", "🙏"].map { ReactionSummary(.emoji($0), count: 2) },
            onTap: { _ in },
            onShowAll: {}
        )
        ReactionStrip([ReactionSummary(.emoji("👍"), count: 3, includesYou: true)], onTap: { _ in })
            .forcingAccessibility(.differentiatesWithoutColor)
    }
}
