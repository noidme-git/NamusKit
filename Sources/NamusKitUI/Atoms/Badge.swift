import SwiftUI

/// A small mark with a count or a short label, such as unread messages or "New": a capsule, or a rounded rectangle
/// where the theme's controls are.
///
/// A count of zero or less shows nothing; a count above `maximum` shows "99+" and VoiceOver says "More than 99".
/// The badge is drawn in its tone's fill, or in neutral colours where `badgeProminence` is decreased (for example,
/// a muted conversation).
///
/// ```swift
/// Badge(count: unread)
/// Badge("New", tone: .success)
/// Badge(count: unread).badgeProminence(.decreased)
/// ```
public struct Badge: View {
    private enum Content: Equatable {
        case count(BadgeCount)
        case label(Text)
    }

    private let content: Content
    private let tone: Tone

    /// Creates a badge with a count.
    ///
    /// - Parameters:
    ///   - count: The number to show; zero or less shows nothing.
    ///   - maximum: The largest number shown; anything larger shows as this number with a plus sign.
    ///   - tone: The tone the badge is drawn in.
    public init(count: Int, maximum: Int = 99, tone: Tone = .accent) {
        content = .count(BadgeCount(count: count, maximum: maximum))
        self.tone = tone
    }

    /// Creates a badge with a short localized label from the app's main bundle.
    public init(_ titleKey: LocalizedStringKey, tone: Tone = .accent) {
        content = .label(Text(titleKey))
        self.tone = tone
    }

    /// Creates a badge with a short label from a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, tone: Tone = .accent) {
        content = .label(Text(titleResource))
        self.tone = tone
    }

    /// Creates a badge with a short label shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, tone: Tone = .accent) {
        content = .label(Text(title))
        self.tone = tone
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.badgeProminence) private var prominence
    @ScaledMetric(relativeTo: .caption) private var minimumSide: CGFloat = 18

    /// The badge.
    public var body: some View {
        switch content {
        case .count(.hidden):
            EmptyView()
        case .count(.exact(let count)):
            capsule(Text(count, format: .number))
        case .count(.overflow(let maximum)):
            capsule(Self.overflow(maximum))
                .accessibilityLabel(Self.spokenOverflow(maximum))
        case .label(let label):
            capsule(label)
        }
    }

    /// "99+": the largest count the badge shows, with a plus sign.
    private static func overflow(_ maximum: Int) -> Text {
        Text("\(maximum)+", bundle: #bundle, comment: "A badge's count above its maximum, such as 99+.")
    }

    /// "More than 99": the same for VoiceOver.
    private static func spokenOverflow(_ maximum: Int) -> Text {
        Text(
            "More than \(maximum)",
            bundle: #bundle,
            comment: "VoiceOver's reading of a badge's count above its maximum."
        )
    }

    private func capsule(_ text: Text) -> some View {
        let palette = theme.palette
        let isMuted = prominence == .decreased
        return text
            .font(theme.typography.font(.caption).weight(.semibold).monospacedDigit())
            .lineLimit(1)
            .foregroundStyle(isMuted ? palette.secondaryText : palette[tone].onFill)
            .padding(.horizontal, theme.spacing.xSmall + theme.spacing.xxSmall)
            .frame(minWidth: minimumSide, minHeight: minimumSide)
            .background(isMuted ? palette.fill : palette[tone].fill, in: theme.corners.smallControl)
    }
}

/// What a count badge shows.
enum BadgeCount: Hashable {
    /// Nothing: the count is zero or less.
    case hidden
    /// The count itself.
    case exact(Int)
    /// The largest count shown, with a plus sign.
    case overflow(maximum: Int)

    /// What a badge shows for `count`, showing at most `maximum` (at least 1).
    init(count: Int, maximum: Int) {
        let maximum = max(maximum, 1)
        if count <= 0 {
            self = .hidden
        } else if count > maximum {
            self = .overflow(maximum: maximum)
        } else {
            self = .exact(count)
        }
    }
}
