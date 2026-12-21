import NamusKitCore
import SwiftUI

/// What a match breakdown counts and says, what VoiceOver hears of it, and what its header does.
enum MatchBreakdownLook {
    /// How many of a breakdown's criteria match, out of how many.
    struct Counts: Hashable, Sendable {
        /// The criteria that match.
        let matching: Int
        /// Every criterion.
        let total: Int
    }

    /// How many of `criteria` match, out of how many: those not known count in the total, never as a match.
    static func counts(_ criteria: [MatchBreakdown.Criterion]) -> Counts {
        Counts(matching: criteria.count(where: { $0.match == .matches }), total: criteria.count)
    }

    /// "7 of 9 match", or "1 of 9 matches": the header's count, whose words agree with how many match, in each
    /// language's form for one and for several.
    static func countWords(_ counts: Counts) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(counts.matching) of \(counts.total) match",
            bundle: #bundle,
            comment: """
                Under the title of a breakdown of how well something matches what a person asked for, such as a \
                profile against their partner preferences: how many of the criteria match, then how many there are, \
                such as 7 of 9 match. Translators may put the numbers in the order the language reads them. The one \
                form is for a single criterion that matches.
                """
        )
    }

    /// The words that say how a criterion matches, which VoiceOver reads after its title and detail.
    static func matchWords(_ match: MatchBreakdown.Match) -> LocalizedStringResource {
        switch match {
        case .matches:
            LocalizedStringResource(
                "match-status.matches",
                defaultValue: "Matches",
                bundle: #bundle,
                comment: "VoiceOver's reading of a criterion, such as an age range, that matches what was asked for."
            )
        case .differs:
            LocalizedStringResource(
                "match-status.differs",
                defaultValue: "Doesn't match",
                bundle: #bundle,
                comment: "VoiceOver's reading of a criterion, such as a diet, that differs from what someone asked for."
            )
        case .unknown:
            LocalizedStringResource(
                "match-status.unknown",
                defaultValue: "Not known",
                bundle: #bundle,
                comment: """
                    VoiceOver's reading of a criterion, such as smoking, where it isn't known whether it matches what \
                    a person asked for, as when the other side hasn't shared it.
                    """
            )
        }
    }

    /// The mark of how a criterion matches: a filled check for a match, a cross for a difference, and a question mark
    /// where it isn't known, so the shape says it as well as the colour.
    static func symbol(_ match: MatchBreakdown.Match) -> String {
        switch match {
        case .matches: "checkmark.circle.fill"
        case .differs: "xmark.circle"
        case .unknown: "questionmark.circle"
        }
    }

    /// The mark's colour: success's for a match, and the neutral colour of a row's symbol otherwise, since a
    /// difference isn't a failure.
    static func coloring(_ match: MatchBreakdown.Match) -> Icon.Coloring {
        match == .matches ? .success : .neutral
    }

    /// The chevron at the header's trailing edge: up while the criteria show, which hides them, else down.
    static func chevron(isExpanded: Bool) -> String {
        isExpanded ? "chevron.up" : "chevron.down"
    }

    /// What VoiceOver hears of the header's button, beyond the title and the count it reads as drawn: the score as a
    /// whole percentage, where there's one, as the ring's own reading would say it, and a hint that says what
    /// activating it does.
    static func headerAccessibility(score: Double?, isExpanded: Bool) -> ViewAccessibility {
        ViewAccessibility(
            value: score.map(PercentReading.spokenValue),
            hint: .kit(
                isExpanded
                    ? LocalizedStringResource(
                        "Hides the criteria",
                        bundle: #bundle,
                        comment: """
                            VoiceOver's hint for the header of a breakdown of how well something matches what a \
                            person asked for, while its criteria show: activating it hides them.
                            """
                    )
                    : LocalizedStringResource(
                        "Shows the criteria",
                        bundle: #bundle,
                        comment: """
                            VoiceOver's hint for the header of a breakdown of how well something matches what a \
                            person asked for, while its criteria are hidden: activating it shows them.
                            """
                    )
            ),
            minimumHitSide: HitArea.minimumSize
        )
    }

    /// What VoiceOver hears of a criterion: one element, its title, then the app's detail and how it matches.
    static func criterionAccessibility(_ criterion: MatchBreakdown.Criterion) -> ViewAccessibility {
        let words = [criterion.detail, Text(matchWords(criterion.match))].compactMap(\.self)
        return .reading(.given(criterion.title), value: SpokenList.joined(words).map(ViewAccessibility.Words.given))
    }

    /// What the header does: writes whether the criteria will show, then hides or shows them in the standard motion
    /// of `motion`.
    static func toggle(_ isExpanded: Binding<Bool>, motion: Theme.MotionStyle, events: MatchBreakdownEvents) {
        events.toggled(isExpanded: !isExpanded.wrappedValue)
        withAnimation(motion.animation(.standard)) {
            isExpanded.wrappedValue.toggle()
        }
    }
}

/// What a match breakdown writes to the log, under "ui.match-breakdown": a person hiding or showing the criteria.
/// Never a criterion, a count or the score.
struct MatchBreakdownEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.match-breakdown"

    /// Events written to `log`, under the breakdown's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person showed the criteria, where `isExpanded`, or hid them.
    func toggled(isExpanded: Bool) {
        log.info("criteriaToggled isExpanded=\(isExpanded)")
    }
}
