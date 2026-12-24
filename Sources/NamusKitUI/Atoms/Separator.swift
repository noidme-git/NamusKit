import SwiftUI

/// A line that divides things, such as rows or sections, in the palette's separator colour.
///
/// It runs the full width it's given, or starts a step of the theme's spacing in, as list rows do so the line lines
/// up with their text. The theme's borders decide how thick it is: one pixel of the screen it's drawn on in most
/// themes, a point in the high-contrast family and with Increase Contrast. It's decoration, so VoiceOver skips it, and
/// it only draws, writing nothing to the log.
///
/// ```swift
/// VStack(spacing: 0) {
///     row
///     Separator(leadingInset: \.large)
///     row
/// }
/// ```
///
/// Don't use it to group content that a list or form already separates: their rows draw their own lines.
///
/// - Made of: a line in the palette's separator colour, as thick as the theme's separator edge.
/// - Used by: ``SharedContactCard``, above its actions; ``OfferCard``, above its answers; ``DataTable``, under each
///   row; ``ChoiceGroup``, ``FactList``,
///   ``BidHistoryList``,
///   ``MatchBreakdown``, ``OptionSearchList``, ``PeoplePicker``, ``PromotionList`` and ``VerificationList``, between
///   their rows; ``PriceBreakdown``, above its total; the sections the templates share, between grouped rows, as
///   ``FormTemplate``, ``InfoTemplate`` and ``SettingsTemplate`` draw them, while ``DetailTemplate`` and
///   ``SearchTemplate`` draw theirs plain, without it; ``OutcomeTemplate``, between its facts; ``DisclosureRowStyle``,
///   under each row; `previewMenu(isPresented:actions:)`, between its actions; and an app's stacks of rows and
///   sections.
public struct Separator: View {
    private let leadingInset: KeyPath<Spacing, CGFloat>?

    /// Creates a separator.
    ///
    /// - Parameter leadingInset: The step of the theme's spacing the line starts in from the leading edge, such as
    ///   `\.large`; nil, the default, for the full width.
    public init(leadingInset: KeyPath<Spacing, CGFloat>? = nil) {
        self.leadingInset = leadingInset
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The separator.
    public var body: some View {
        Rectangle()
            .fill(theme.palette.separator)
            .frame(height: Self.thickness(in: theme.borders, displayScale: displayScale))
            .frame(maxWidth: .infinity)
            .padding(.leading, Self.inset(leadingInset, in: theme.spacing))
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of the line: nothing, since it's decoration.
    nonisolated static let accessibility = ViewAccessibility.hidden

    /// The line's thickness in points: the separator width of `borders`, on a screen of `displayScale` pixels a point.
    nonisolated static func thickness(in borders: Theme.Borders, displayScale: CGFloat) -> CGFloat {
        borders.separator.points(displayScale: displayScale)
    }

    /// How far in the line starts: the step `inset` of `spacing`, or nothing.
    nonisolated static func inset(_ inset: KeyPath<Spacing, CGFloat>?, in spacing: Spacing) -> CGFloat {
        inset.map { spacing[keyPath: $0] } ?? 0
    }
}

#Preview {
    ThemesPreview {
        VStack(alignment: .leading) {
            Text(verbatim: "Full width")
            Separator()
            Text(verbatim: "Inset")
            Separator(leadingInset: \.large)
        }
    }
}
