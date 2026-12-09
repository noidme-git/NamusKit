import SwiftUI

/// A word that fades in over a card as people drag it towards an action, such as "Like" or "Pass", so they see what
/// letting go will do.
///
/// The word is in the theme's heavy title type, outlined and drawn on the surface the theme gives controls over media,
/// tinted with the tone: clear glass in the glass family, the tone's fill where the theme draws that surface solid.
/// Either way its words and outline take the colour that reads there. Its opacity follows `progress`, from hidden at 0
/// to shown at 1, so it moves with the finger and needs no animation of its own. The view that owns the drag places
/// it on the card.
///
/// ```swift
/// ProfileCard(profile)
///     .overlay(alignment: .topLeading) {
///         SwipeStamp("Like", tone: .success, progress: max(drag.width / threshold, 0))
///             .padding()
///     }
/// ```
///
/// VoiceOver skips it: the card names its actions, such as "Like" and "Pass", in place of the gesture. It writes
/// nothing to the log; the card writes the swipe.
///
/// Don't make the swipe the only way to act: give the card buttons, or accessibility actions, for the same choices.
///
/// - Made of: the app's words on the theme's floating surface, faded in with the drag's progress.
/// - Used by: an app's swiped cards.
public struct SwipeStamp: View {
    private let title: Text
    private let tone: Tone
    private let progress: Double

    /// Creates a stamp with a localized string from the app's main bundle.
    public init(_ titleKey: LocalizedStringKey, tone: Tone = .accent, progress: Double) {
        self.init(Text(titleKey), tone: tone, progress: progress)
    }

    /// Creates a stamp with a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, tone: Tone = .accent, progress: Double) {
        self.init(Text(titleResource), tone: tone, progress: progress)
    }

    /// Creates a stamp with a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, tone: Tone = .accent, progress: Double) {
        self.init(Text(title), tone: tone, progress: progress)
    }

    /// Creates a stamp with a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What letting go will do, in a word: "Like", "Pass".
    ///   - tone: The tone of the action: success for a like, danger for a pass.
    ///   - progress: How far the drag has gone towards the action, from 0 (not at all: hidden) to 1 (far enough to
    ///     act: shown). Below 0, or not a number, hides it; above 1 shows it.
    public init(_ title: Text, tone: Tone = .accent, progress: Double) {
        self.title = title
        self.tone = tone
        self.progress = progress
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.displayScale) private var displayScale

    /// The stamp.
    public var body: some View {
        let shape = SurfaceShape.roundedRectangle(radius: theme.corners.medium)
        let padding = theme.density.controlPadding(.regular)
        title
            .font(theme.typography.font(.title).weight(.heavy))
            .lineLimit(1)
            .minimumScaleFactor(SwipeStampMetrics.minimumTitleScale)
            .padding(.horizontal, padding.horizontal)
            .padding(.vertical, padding.vertical)
            .overlay(
                shape.strokeBorder(.foreground, lineWidth: theme.borders.emphasized.points(displayScale: displayScale))
            )
            .surface(SurfaceRequest(role: .overlayOnMedia, tint: tone), in: shape)
            .opacity(Self.opacity(for: progress))
            .viewAccessibility(Self.accessibility)
    }

    /// What VoiceOver hears of it: nothing, since the card names its actions in place of the gesture.
    nonisolated static let accessibility = ViewAccessibility.hidden

    /// The stamp's opacity at `progress`: the progress kept between 0 and 1, and 0 when it isn't a number.
    nonisolated static func opacity(for progress: Double) -> Double {
        progress.isNaN ? 0 : min(max(progress, 0), 1)
    }
}

/// A swipe stamp's sizes besides the theme's.
enum SwipeStampMetrics {
    /// How far the word shrinks to fit the card before it's cut: to half its size, so a long word in another
    /// language still shows whole.
    static let minimumTitleScale: CGFloat = 0.5
}

#Preview("Swipe stamp") {
    ThemesPreview {
        SwipeStamp(Text(verbatim: "Like"), tone: .success, progress: 1)
        SwipeStamp(Text(verbatim: "Pass"), tone: .danger, progress: 0.6)
    }
}
