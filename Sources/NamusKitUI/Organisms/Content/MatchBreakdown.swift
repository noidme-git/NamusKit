import NamusKitCore
import SwiftUI

/// How well something matches what a person asked for, such as a profile against their partner preferences or a home
/// against a search: how many of the app's criteria match, a score in a ring where the app gives one, and each
/// criterion with whether it matches.
///
/// The app passes the criteria, in its words and its order, and whether each matches, doesn't, or isn't known, such as
/// a detail the other side hasn't shared; and the score, where it works one out. The kit counts the criteria that match
/// and says so, "7 of 9 match", and never works out a score of its own. Each criterion has a mark that says how it
/// matches by its shape as well as its colour: a filled check for a match, a cross for a difference, a question mark
/// where it isn't known. A person may hide the criteria, leaving the count and the score, and show them again.
///
/// ```swift
/// MatchBreakdown(Text("Your preferences"), score: 0.78, criteria: [
///     .init(id: "age", title: Text("Age"), detail: Text("28 to 32"), match: .matches),
///     .init(id: "diet", title: Text("Diet"), detail: Text("Vegetarian"), match: .differs),
///     .init(id: "smoking", title: Text("Smoking"), match: .unknown)
/// ])
/// ```
///
/// - States: the criteria shown or hidden; every criterion matching, some, or none; with or without a score.
/// - Interactions: a tap on the header hides or shows the criteria, in the theme's standard motion.
///
/// VoiceOver reads the header as a button: the title and the count, the score as a whole percentage, and a hint that
/// says what activating it does; then each criterion as one element, its title, the app's detail, and "Matches",
/// "Doesn't match" or "Not known". The words wrap rather than being cut short, every part starts at the leading edge,
/// so it mirrors in right-to-left languages, and it sits on the theme's card surface with the theme's spacing.
///
/// It writes to the log under "ui.match-breakdown", at info, a person hiding or showing the criteria. Never a
/// criterion, a count or the score, which say something about the people matched.
///
/// Don't use it to rate something, such as a product: that's a ``RatingBreakdown``. Don't use it for facts that don't
/// match or differ: that's a ``FactList``.
///
/// - Made of: a button with a `Gauge` in the ``RingGaugeStyle``, the title and the count in text roles and an ``Icon``,
///   then for each criterion a ``Separator`` and a row of an ``Icon`` and words in text roles, on the card
///   `surface(_:)`.
/// - Used by: an app's profiles, listings and search results.
public struct MatchBreakdown: View {
    /// One thing the person asked for, and whether it matches.
    public struct Criterion: Sendable, Equatable, Identifiable {
        /// The criterion's identifier, unique within the breakdown, which the log never writes.
        public var id: String
        /// What was asked for, such as "Age".
        public var title: Text
        /// The other side's value, or what was asked for, such as "28 to 32"; nil for none.
        public var detail: Text?
        /// Whether it matches.
        public var match: Match

        /// Creates a criterion.
        ///
        /// - Parameters:
        ///   - id: Its identifier, unique within the breakdown.
        ///   - title: What was asked for.
        ///   - detail: The other side's value, or what was asked for; nil, the default, for none.
        ///   - match: Whether it matches.
        public init(id: String, title: Text, detail: Text? = nil, match: Match) {
            self.id = id
            self.title = title
            self.detail = detail
            self.match = match
        }
    }

    /// Whether a criterion matches.
    public enum Match: Sendable, Hashable, CaseIterable {
        /// It matches.
        case matches
        /// It doesn't.
        case differs
        /// It isn't known, such as a detail the other side hasn't shared.
        case unknown
    }

    private let title: Text
    private let score: Double?
    private let criteria: [Criterion]

    /// Creates a breakdown titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the criteria are, such as "Your preferences".
    ///   - score: How well it matches, from 0 to 1, as the app works it out; nil, the default, for no score.
    ///   - criteria: Each criterion, in the order they show.
    public init(_ titleKey: LocalizedStringKey, score: Double? = nil, criteria: [Criterion]) {
        self.init(Text(titleKey), score: score, criteria: criteria)
    }

    /// Creates a breakdown titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, score: Double? = nil, criteria: [Criterion]) {
        self.init(Text(titleResource), score: score, criteria: criteria)
    }

    /// Creates a breakdown titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, score: Double? = nil, criteria: [Criterion]) {
        self.init(Text(title), score: score, criteria: criteria)
    }

    /// Creates a breakdown titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the criteria are, such as "Your preferences".
    ///   - score: How well it matches, from 0 to 1, as the app works it out; nil, the default, for no score.
    ///   - criteria: Each criterion, in the order they show.
    public init(_ title: Text, score: Double? = nil, criteria: [Criterion]) {
        self.title = title
        self.score = score
        self.criteria = criteria
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isExpanded = true

    /// The breakdown.
    public var body: some View {
        let spacing = theme.spacing
        let counts = MatchBreakdownLook.counts(criteria)
        VStack(alignment: .leading, spacing: spacing.small) {
            Button {
                MatchBreakdownLook.toggle($isExpanded, motion: theme.motion, events: MatchBreakdownEvents(log: log))
            } label: {
                header(counts: counts)
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(MatchBreakdownLook.headerAccessibility(score: score, isExpanded: isExpanded))
            if isExpanded {
                ForEach(criteria) { criterion in
                    Separator()
                    MatchCriterionRow(criterion: criterion)
                }
            }
        }
        .padding(spacing.medium)
        .surface(.card)
    }

    /// The score's ring, where there's one, the title and the count, and the chevron that says whether the criteria
    /// show.
    private func header(counts: MatchBreakdownLook.Counts) -> some View {
        HStack(spacing: theme.spacing.medium) {
            if let score {
                Gauge(value: TrackLook.share(score)) {
                    EmptyView()
                } currentValueLabel: {
                    PercentReading.spokenText(score)
                }
                .gaugeStyle(.ring)
                .viewAccessibility(.hidden)
            }
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                title
                    .textRole(.headline)
                    .fixedSize(horizontal: false, vertical: true)
                Text(MatchBreakdownLook.countWords(counts))
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Icon(systemImage: MatchBreakdownLook.chevron(isExpanded: isExpanded), textStyle: .body)
        }
        .textMarkRoom()
        .contentShape(.rect)
    }
}

/// One criterion: the mark of how it matches, its title, and the app's detail under it.
private struct MatchCriterionRow: View {
    let criterion: MatchBreakdown.Criterion

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
            Icon(
                systemImage: MatchBreakdownLook.symbol(criterion.match),
                coloring: MatchBreakdownLook.coloring(criterion.match)
            )
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                criterion.title
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
                if let detail = criterion.detail {
                    detail
                        .textRole(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .textMarkRoom()
        .viewAccessibility(MatchBreakdownLook.criterionAccessibility(criterion))
    }
}

#Preview("Match breakdown") {
    ThemesPreview {
        MatchBreakdown(Text(verbatim: "Your preferences"), score: 0.78, criteria: [
            .init(id: "age", title: Text(verbatim: "Age"), detail: Text(verbatim: "28 to 32"), match: .matches),
            .init(id: "diet", title: Text(verbatim: "Diet"), detail: Text(verbatim: "Vegetarian"), match: .differs),
            .init(id: "smoking", title: Text(verbatim: "Smoking"), match: .unknown)
        ])
        .frame(width: 340)
    }
}
