import SwiftUI

/// A small mark with a count or a short label, such as unread messages or "New": a capsule, or a rounded rectangle
/// where the theme's controls are.
///
/// A count of zero or less shows nothing; a count above `maximum` shows "99+" and VoiceOver says "More than 99".
/// A discount shows "50% off", rounded down to a whole percent, and nothing under 1%. The badge is drawn in its
/// tone's fill, or in neutral colours where `badgeProminence` is decreased (for example, a muted conversation). Its
/// words stay on one line, and wrap at the accessibility text sizes rather than being cut short.
///
/// ```swift
/// Badge(count: unread)
/// Badge("New", tone: .success)
/// Badge(discount: product.price.discountFraction(from: product.mrp))
/// Badge(count: unread).badgeProminence(.decreased)
/// ```
///
/// VoiceOver reads its count or words; a count above the maximum as "More than 99", and a discount as "50 percent
/// off". The badge only draws, and writes nothing to the log: the app writes the change that sets it.
///
/// Don't put a sentence in it: it holds a count or a word or two. Say more with a ``Banner`` or text beside it.
///
/// - Made of: the count or words in the caption style, on the tone's fill in the theme's small-control shape.
/// - Used by: ``ListRow``'s trailing content, and an app's counts and labels.
public struct Badge: View {
    private enum Content: Equatable {
        case count(BadgeCount)
        case label(Text)
        case discount(percent: Int?)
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

    /// Creates a badge with a discount, such as "50% off": rounded down to a whole percent, so it never promises more
    /// than the saving, and showing nothing under 1% or above 100%, or for nil.
    ///
    /// Pass ``Price/discountFraction(from:)``, which gives nil when there's no discount to show. To say a discount
    /// another way, such as "Flat ₹100 off", give the badge your own words instead.
    ///
    /// - Parameters:
    ///   - discount: The saving as a fraction of the price before it: 0.5 is "50% off".
    ///   - tone: The tone the badge is drawn in; success by default.
    public init(discount: Decimal?, tone: Tone = .success) {
        content = .discount(percent: Self.discountPercent(discount))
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

    /// Creates a badge with a short label in a `Text` you have formatted or styled.
    public init(_ title: Text, tone: Tone = .accent) {
        content = .label(title)
        self.tone = tone
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.badgeProminence) private var prominence
    @ScaledMetric(relativeTo: .caption) private var minimumSide = BadgeMetrics.minimumSide

    /// The badge.
    public var body: some View {
        switch content {
        case .count(.hidden), .discount(percent: nil):
            EmptyView()
        case .count(.exact(let count)):
            capsule(Text(count, format: .number))
        case .count(.overflow(let maximum)):
            capsule(Self.overflow(maximum))
        case .label(let label):
            capsule(label)
        case .discount(percent: let percent?):
            capsule(Self.discount(percent))
        }
    }

    /// What VoiceOver hears of the badge: its count or words as they show, a count above the maximum as "More than
    /// 99", and a discount as "50 percent off". A badge that shows nothing has nothing to read.
    var accessibility: ViewAccessibility {
        switch content {
        case .count(.hidden), .discount(percent: nil):
            .hidden
        case .count(.exact), .label:
            ViewAccessibility()
        case .count(.overflow(let maximum)):
            ViewAccessibility(label: .text(Self.spokenOverflow(maximum)))
        case .discount(percent: let percent?):
            ViewAccessibility(label: .text(Self.spokenDiscount(percent)))
        }
    }

    /// The whole percent a discount badge shows for `fraction`, by ``Price``'s one rule: rounded down, and nil under
    /// 1%, above 100% or for no fraction.
    nonisolated static func discountPercent(_ fraction: Decimal?) -> Int? {
        guard let fraction, let shown = Price.shownDiscount(fraction) else { return nil }
        return NSDecimalNumber(decimal: shown * 100).intValue
    }

    /// "50% off": a discount, with the percent written as the locale writes one.
    private static func discount(_ percent: Int) -> Text {
        Text(
            "\(Decimal(percent) / 100, format: .percent) off",
            bundle: #bundle,
            comment: "A badge's discount, such as 50% off. The percent is already written as the language writes one."
        )
    }

    /// "50 percent off": the same for VoiceOver.
    private static func spokenDiscount(_ percent: Int) -> Text {
        Text(
            "\(percent) percent off",
            bundle: #bundle,
            comment: "VoiceOver's reading of a badge's discount, such as 50 percent off."
        )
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
            .lineLimit(theme.labelLineLimit)
            .foregroundStyle(isMuted ? palette.secondaryText : palette[tone].onFill)
            .padding(.horizontal, theme.spacing.xSmall + theme.spacing.xxSmall)
            .frame(minWidth: minimumSide, minHeight: minimumSide)
            .background(isMuted ? palette.fill : palette[tone].fill, in: theme.corners.smallControl)
            .viewAccessibility(accessibility)
    }
}

/// A badge's size.
enum BadgeMetrics {
    /// The side a badge is at least, at the default text size, so a one-digit count sits in a circle where the theme's
    /// controls are capsules. It grows with the caption's text size, as the badge's words do.
    static let minimumSide: CGFloat = 18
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

#Preview {
    ThemesPreview {
        HStack {
            Badge(count: 7)
            Badge(count: 1_000)
            Badge(discount: Decimal(string: "0.5"))
            Badge(discount: Decimal(string: "0.339"), tone: .danger)
            Badge(count: 3).badgeProminence(.decreased)
        }
    }
}
