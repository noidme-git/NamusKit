import SwiftUI

/// A count on an icon button: how many, its tone, where it sits, and what VoiceOver hears of it. The one place the kit
/// puts a badge on a control: an app's count, the filter bar's filters and the jump button's new items.
struct IconButtonBadge: Equatable {
    /// Where on the button the badge sits.
    enum Placement: Equatable {
        /// Over the symbol's top trailing corner, inside the button: the top left left to right, the top right right
        /// to left.
        case topTrailing
        /// Over the middle of the button's top edge, half above it, as a jump button's count is.
        case topCentre

        /// The corner or edge of the button the badge is laid at.
        var alignment: Alignment {
            switch self {
            case .topTrailing: .topTrailing
            case .topCentre: .top
            }
        }
    }

    /// How many; zero or less shows no badge.
    let count: Int
    /// The tone the badge is drawn in.
    var tone: Tone = .accent
    /// Where it sits.
    var placement = Placement.topTrailing
    /// What VoiceOver reads after the button's name, in the owner's words, such as "3 applied"; nil for the badge's
    /// own, "3" or "More than 99".
    var spoken: ViewAccessibility.Words?

    /// What VoiceOver reads of the count after the button's name: the owner's words or the badge's own; nothing where
    /// there's no count.
    var spokenCount: ViewAccessibility.Words? {
        guard count > 0 else { return nil }
        return spoken ?? Badge.spokenCount(count)
    }
}

/// An icon button's count, drawn over it: a mark on the button, never an element or a target of its own, so
/// VoiceOver reads the count as the button's value and a tap on the badge is the button's.
struct IconButtonBadgeMark: View {
    let badge: IconButtonBadge

    var body: some View {
        // A mark on the button, never a target of its own: a tap on it is the button's.
        Badge(count: badge.count, tone: badge.tone)
            .alignmentGuide(.top) { dimensions in
                badge.placement == .topCentre ? dimensions[VerticalAlignment.center] : dimensions[.top]
            }
            .viewAccessibility(.hidden)
            .allowsHitTesting(false)
    }
}
