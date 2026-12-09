import SwiftUI

/// A small mark with a count, a short label or a symbol, such as unread messages, "New" or "@" for a mention: a
/// capsule, or a rounded rectangle where the theme's controls are.
///
/// A count of zero or less shows nothing; a count above `maximum` shows "99+" and VoiceOver says "More than 99".
/// A discount shows "50% off", rounded down to a whole percent, and nothing under 1%. A symbol badge shows one SF
/// Symbol, such as a crown or a star; VoiceOver reads its name, and skips one without a name, whose row already says
/// what it means. The badge is drawn in its tone's fill, or in neutral colours where `badgeProminence` is decreased
/// (for example, a muted conversation).
///
/// ```swift
/// Badge(count: unread)
/// Badge("New", tone: .success)
/// Badge(discount: product.price.discountFraction(from: product.mrp))
/// Badge(count: unread).badgeProminence(.decreased)
/// Badge("Mentioned", systemImage: "at")
/// ```
///
/// Don't put a whole sentence in a badge; put it in the row's text. The badge only draws, and writes nothing to the
/// log: the app writes the change that sets it.
public struct Badge: View {
    private enum Content: Equatable {
        case count(BadgeCount)
        case label(Text)
        case discount(percent: Int?)
        case symbol(String, name: Text?)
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

    /// Creates a badge with an SF Symbol that VoiceOver skips, because the row it sits in already says what it means.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol to show, such as "at" for a mention or "crown.fill" for a premium member.
    ///   - tone: The tone the badge is drawn in.
    public init(systemImage: String, tone: Tone = .accent) {
        content = .symbol(systemImage, name: nil)
        self.tone = tone
    }

    /// Creates a badge with an SF Symbol and its name, a localized string from the app's main bundle, which VoiceOver
    /// reads.
    ///
    /// - Parameters:
    ///   - nameKey: What the symbol means, for VoiceOver, such as "Mentioned".
    ///   - systemImage: The SF Symbol to show.
    ///   - tone: The tone the badge is drawn in.
    public init(_ nameKey: LocalizedStringKey, systemImage: String, tone: Tone = .accent) {
        content = .symbol(systemImage, name: Text(nameKey))
        self.tone = tone
    }

    /// Creates a badge with an SF Symbol and its name, from a localized string resource, such as one from a package's
    /// own bundle.
    ///
    /// - Parameters:
    ///   - nameResource: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to show.
    ///   - tone: The tone the badge is drawn in.
    @_disfavoredOverload
    public init(_ nameResource: LocalizedStringResource, systemImage: String, tone: Tone = .accent) {
        content = .symbol(systemImage, name: Text(nameResource))
        self.tone = tone
    }

    /// Creates a badge with an SF Symbol and its name, read as it is.
    ///
    /// - Parameters:
    ///   - name: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to show.
    ///   - tone: The tone the badge is drawn in.
    @_disfavoredOverload
    public init<Name: StringProtocol>(_ name: Name, systemImage: String, tone: Tone = .accent) {
        content = .symbol(systemImage, name: Text(name))
        self.tone = tone
    }

    /// Creates a badge with an SF Symbol and its name as a `Text`.
    ///
    /// - Parameters:
    ///   - name: What the symbol means, for VoiceOver.
    ///   - systemImage: The SF Symbol to show.
    ///   - tone: The tone the badge is drawn in.
    public init(_ name: Text, systemImage: String, tone: Tone = .accent) {
        content = .symbol(systemImage, name: name)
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
        case .discount(percent: nil):
            EmptyView()
        case .discount(percent: let percent?):
            capsule(Self.discount(percent))
                .accessibilityLabel(Self.spokenDiscount(percent))
        case .symbol(let systemImage, let name):
            capsule(Icon(systemImage: systemImage, coloring: .inherited))
                .accessibilityReading(Self.symbolReading(name: name))
        }
    }

    /// What VoiceOver reads for a symbol badge: its name, or nothing for one without a name.
    static func symbolReading(name: Text?) -> AccessibilityReading {
        name.map { AccessibilityReading(label: .given($0)) } ?? .hidden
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

    private func capsule(_ content: some View) -> some View {
        let palette = theme.palette
        let isMuted = prominence == .decreased
        return content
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

#Preview {
    ThemesPreview {
        HStack {
            Badge(count: 7)
            Badge(count: 1_000)
            Badge(discount: Decimal(string: "0.5"))
            Badge(discount: Decimal(string: "0.339"), tone: .danger)
            Badge(count: 3).badgeProminence(.decreased)
            Badge(Text(verbatim: "Mentioned"), systemImage: "at")
            Badge(systemImage: "crown.fill", tone: .warning)
        }
    }
}
