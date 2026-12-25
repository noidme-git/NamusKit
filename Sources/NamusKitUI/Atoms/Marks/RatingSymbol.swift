import SwiftUI

/// One symbol of a rating, such as a star, filled from its leading edge by a share from 0 to 1: empty, partly filled
/// or full.
///
/// A row of them shows an average (4.3 stars: four full, and the fifth filled to 0.3) or the rating someone picks.
/// The filled part is drawn in the tone's colour and the rest as the symbol's outline in the palette's icon colour,
/// so how full a symbol is shows by its shape as well as its colour, and both read on every surface. It fills from
/// the leading edge: from the right in a right-to-left layout.
///
/// ```swift
/// RatingSymbol(fill: 0.5)
/// RatingSymbol(fill: 1, systemImage: "heart", size: .input)
/// ```
///
/// VoiceOver skips it: the view that shows the rating reads the whole of it, such as "Rated 4.3 out of 5". It writes
/// nothing to the log, since it only draws the share it's given.
///
/// Don't use it as a control by itself: a control people rate with puts each symbol in a button, which takes the tap
/// and names the rating.
///
/// - Made of: an ``Icon`` drawn empty in the colour for marks, and the same ``Icon`` filled in the tone over it, to its
///   share, following the text sizes its ``Size`` does.
/// - Used by: ``RatingIndicator``, ``RatingPicker``, and an app's ratings, a row of them per rating.
public struct RatingSymbol: View {
    /// How large a rating symbol is.
    public enum Size: Sendable, Hashable, CaseIterable {
        /// Beside a rating's numbers, in a row or on a card: the size of subheadline text, growing with it at every
        /// text size, as the numbers do.
        case display
        /// In a control people rate with: the size of title text, growing with it up to the second accessibility
        /// size, about half as large again, as a slider's parts do, so a row of five keeps to a phone's width at every
        /// text size. The control gives each symbol its tap area.
        case input

        /// The text style the symbol is sized to; it grows with Dynamic Type.
        var textStyle: Font.TextStyle {
            switch self {
            case .display: .subheadline
            case .input: .title
            }
        }

        /// The text sizes the symbol follows: every one beside numbers; up to the second accessibility size in a
        /// control, where a row of title-sized symbols any larger would run past a phone's width.
        var textSizes: ClosedRange<DynamicTypeSize> {
            switch self {
            case .display: .xSmall ... .accessibility5
            case .input: .xSmall ... .accessibility2
            }
        }
    }

    private let fill: RatingFill
    private let systemImage: String
    private let tone: Tone
    private let size: Size

    /// Creates a rating symbol.
    ///
    /// - Parameters:
    ///   - fill: How much of the symbol is filled, from 0 (empty) to 1 (full). Below 0, or not a number, is empty;
    ///     above 1 is full.
    ///   - systemImage: The SF Symbol to draw, by the name of its outline, such as "star" or "heart": the outline
    ///     shows the empty part and the symbol's filled variant the filled part. A star by default.
    ///   - tone: The colour of the filled part: warning's, the amber stars are usually drawn in, by default.
    ///   - size: How large the symbol is.
    public init(fill: Double, systemImage: String = "star", tone: Tone = .warning, size: Size = .display) {
        self.fill = RatingFill(fill)
        self.systemImage = systemImage
        self.tone = tone
        self.size = size
    }

    /// The symbol.
    public var body: some View {
        Icon(systemImage: systemImage, coloring: .neutral, textStyle: size.textStyle)
            .symbolVariant(.none)
            .overlay {
                Icon(systemImage: systemImage, coloring: .tone(tone), textStyle: size.textStyle)
                    .symbolVariant(.fill)
                    .mask(alignment: .leading) {
                        LeadingShare(share: fill.share)
                    }
            }
            .dynamicTypeSize(size.textSizes)
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the view that shows the rating reads the whole of it.
    nonisolated static let accessibility = ViewAccessibility.hidden
}

/// How full a rating symbol is.
package enum RatingFill: Hashable {
    /// Nothing filled.
    case empty
    /// Filled by a share between 0 and 1, both left out.
    case partial(Double)
    /// Wholly filled.
    case full

    /// The fill for `share`: empty at 0 or below, or when it isn't a number; full at 1 or above.
    init(_ share: Double) {
        if share.isNaN || share <= 0 {
            self = .empty
        } else if share >= 1 {
            self = .full
        } else {
            self = .partial(share)
        }
    }

    /// The fill of the symbol at `position` in a row showing `rating`: the symbols up to the rating full, the one it
    /// falls in filled by its fraction, and the rest empty. Positions count from 1, as ratings do, so a rating of 4.3
    /// fills positions 1 to 4 and 0.3 of position 5.
    package init(position: Int, rating: Double) {
        self.init(rating - Double(position - 1))
    }

    /// The share filled, from 0 to 1.
    package var share: Double {
        switch self {
        case .empty: 0
        case .partial(let share): share
        case .full: 1
        }
    }
}

/// A rectangle as wide as `share` of the space it's given, from the leading edge: the mask over a symbol's filled
/// part. Layout puts it at the leading edge, so it mirrors in a right-to-left layout.
private struct LeadingShare: View {
    let share: Double

    var body: some View {
        GeometryReader { proxy in
            Rectangle()
                .frame(width: proxy.size.width * share)
        }
    }
}

#Preview("Rating symbol") {
    ThemesPreview {
        RatingSymbol(fill: 1)
        RatingSymbol(fill: 0.5)
        RatingSymbol(fill: 0)
        RatingSymbol(fill: 0.3, size: .input)
        RatingSymbol(fill: 1, systemImage: "heart", tone: .danger, size: .input)
    }
}
