import SwiftUI

/// A small mark with a count, a short label or a symbol, such as unread messages, "New" or "@" for a mention: a
/// capsule, or a rounded rectangle where the theme's controls are.
///
/// A count of zero or less shows nothing; a count above `maximum` shows "99+" and VoiceOver says "More than 99".
/// A discount shows "50% off", rounded down to a whole percent, and nothing under 1%. A symbol badge shows one SF
/// Symbol, such as a crown or a star. The badge is drawn in its tone's fill, or in neutral colours where
/// `badgeProminence` is decreased (for example, a muted conversation). Its words stay on one line, and wrap at the
/// accessibility text sizes rather than being cut short. It's at least as tall and as wide as its least side, which
/// ``BadgeTokens`` set, so a one-digit count sits in a circle.
///
/// The badge has no animation of its own. When the app changes its count inside an animation, as `withAnimation`
/// does, its digits roll to the new count, up or down as it moves, and it grows for a moment, timed by that
/// animation; a count the app sets without animation changes in place. Where Reduce Motion is on, or the theme's
/// motion is reduced, the count changes in place even inside the app's animation; `badgeTransition(.none)` keeps the
/// badges of a part of an app still in the same way, and ``BadgeTokens`` set how much they grow. A count badge comes
/// and goes with the change that shows or hides it: where that change is animated, it arrives grown and settles, or
/// fades where motion is reduced.
///
/// ```swift
/// Badge(count: unread)
/// Badge("New", tone: .success)
/// Badge(discount: product.price.discountFraction(from: product.mrp))
/// Badge(count: unread).badgeProminence(.decreased)
/// Badge("Mentioned", systemImage: "at")
///
/// withAnimation(theme.motion.animation(.quick)) { cart.add(item) }  // the cart's badge rolls and grows
/// ```
///
/// VoiceOver reads its count or words; a count above the maximum as "More than 99", a discount as "50 percent off",
/// and a symbol by its name, skipping one without a name, whose row already says what it means. A count that changes
/// is read anew where VoiceOver next reads it, and announced by nothing of the badge's own: the control or row that
/// holds it reads the new count. The badge only draws, and writes nothing to the log: the app writes the change that
/// sets it.
///
/// Don't put a sentence in it: it holds a count, a word or two, or a symbol. Say more with a ``Banner`` or text
/// beside it.
///
/// - Made of: the count or words in the caption style, or an ``Icon``, on the tone's fill in the theme's
///   small-control shape; a count changes through the theme's motion.
/// - Used by: ``ListRow``'s trailing content, ``AvatarStack``'s count of the rest, ``SwipeActionBar``'s allowances,
///   ``BidPanel``'s standing,
///   ``OrderRow``'s status,
///   ``ActionTile``'s count, ``AddressCard``, ``FilterBar``, ``JumpButton``, ``PaymentMethodRow``, ``PriceLabel``,
///   ``CategoryTile``'s word,
///   ``PhotoSlotGrid``'s main photo,
///   ``IconButton``'s count,
///   ``PromotionList``'s Applied, Used and Expired,
///   ``InstallmentPlanPicker``'s No interest,
///   ``ChipGroup``'s and ``SwatchPicker``'s discounts, ``FilterSheet``'s chosen counts,
///   ``ProfileTile``'s New, ``ThreadRow``'s counts and mentions, ``VoiceClipPlayer``, and an app's counts, labels and
///   marks.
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

    /// Creates a badge with a short label in a `Text` you have formatted or styled.
    public init(_ title: Text, tone: Tone = .accent) {
        content = .label(title)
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
    @Environment(\.badgeTransition) private var transition

    /// The badge.
    public var body: some View {
        switch content {
        case .count(.hidden), .discount(percent: nil):
            EmptyView()
        case .count(let count):
            counted(count)
        case .label(let label):
            capsule(label)
        case .discount(percent: let percent?):
            capsule(Self.discount(percent))
        case .symbol(let systemImage, _):
            capsule(Icon(systemImage: systemImage, coloring: .inherited))
        }
    }

    /// What VoiceOver hears of the badge: its count or words as they show, a count above the maximum as "More than
    /// 99", a discount as "50 percent off", and a symbol by its name. A badge that shows nothing, or a symbol without
    /// a name, has nothing to read.
    var accessibility: ViewAccessibility {
        switch content {
        case .count(.hidden), .discount(percent: nil), .symbol(_, name: nil):
            .hidden
        case .count(.exact), .label:
            ViewAccessibility()
        case .count(.overflow(let maximum)):
            ViewAccessibility(label: .words(Self.spokenOverflow(maximum)))
        case .discount(percent: let percent?):
            ViewAccessibility(label: .words(Self.spokenDiscount(percent)))
        case .symbol(_, name: let name?):
            .reading(.given(name))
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
    private static func spokenDiscount(_ percent: Int) -> ViewAccessibility.Words {
        .kit(spokenDiscountWords(percent))
    }

    /// The words of ``spokenDiscount(_:)``, for a view that reads a discount badge's words with its own, as an option's
    /// price line does; read from anywhere, as ``discountPercent(_:)`` is.
    nonisolated static func spokenDiscountWords(_ percent: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(percent) percent off",
            bundle: #bundle,
            comment: "VoiceOver's reading of a badge's discount, such as 50 percent off."
        )
    }

    /// "99+": the largest count the badge shows, with a plus sign.
    private static func overflow(_ maximum: Int) -> Text {
        Text(overflowWords(maximum))
    }

    /// The words of ``overflow(_:)``, for the tests that read them in each language.
    static func overflowWords(_ maximum: Int) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(maximum)+",
            bundle: #bundle,
            comment: "A badge's count above its maximum, such as 99+."
        )
    }

    /// What VoiceOver reads of a count badge showing `count`, at most `maximum`, as the value of the control it sits
    /// on: the count as the reader's language writes it, "More than 99" above the maximum, and nothing for none.
    nonisolated static func spokenCount(_ count: Int, maximum: Int = 99) -> ViewAccessibility.Words? {
        switch BadgeCount(count: count, maximum: maximum) {
        case .hidden: nil
        case .exact(let count): .formatted(count, format: IntegerFormatStyle<Int>.number)
        case .overflow(let maximum): spokenOverflow(maximum)
        }
    }

    /// "More than 99": the same for VoiceOver.
    private nonisolated static func spokenOverflow(_ maximum: Int) -> ViewAccessibility.Words {
        .kit(LocalizedStringResource(
            "More than \(maximum)",
            bundle: #bundle,
            comment: "VoiceOver's reading of a badge's count above its maximum."
        ))
    }

    /// A count badge: its count, or the maximum with a plus sign, in one view whichever it shows, so the digits roll
    /// from one to the other. It moves only as the app's animated change moves it, as ``BadgeCountMotion`` says: its
    /// digits roll and it grows on the way, or, where it keeps still, the app's animation is taken off its count. It
    /// arrives grown where its arrival is animated.
    private func counted(_ count: BadgeCount) -> some View {
        let motion = BadgeCountMotion(tokens: theme.components.badge, motion: theme.motion, transition: transition)
        let shown = Double(count.shown)
        return capsule(Self.countText(count))
            .motionNumberChange(shown, rolls: motion.moves)
            .modifier(BadgeGrowEffect(count: shown, peak: motion.growScale))
            .transaction(value: count) { motion.time(&$0) }
            .motionTransition(.scale(motion.growScale).combined(with: .opacity))
    }

    /// What a count badge shows: the count, or the maximum with a plus sign.
    private static func countText(_ count: BadgeCount) -> Text {
        switch count {
        case .overflow(let maximum): overflow(maximum)
        case .exact(let number): Text(number, format: .number)
        case .hidden: Text(verbatim: "")
        }
    }

    private func capsule(_ content: some View) -> some View {
        content
            .badgeChrome(tone: tone, isMuted: prominence == .decreased)
            .viewAccessibility(accessibility)
    }
}

/// A badge's size.
enum BadgeMetrics {
    /// How far a badge's least side grows with the caption's text size: with the text, up to twice, as indicator dots
    /// do. The badge's words grow on past it, and the badge with them.
    static let growth = DynamicTypeGrowth.twice

    /// The side a badge with `tokens` is at least at `density`, while caption text is drawn at `textScale` times its
    /// default size: the tokens' side, or 18 points where they give none, never below 0, scaled by the density onto
    /// the 2-point grid, so at least 2 points, then grown with the text, in whole points.
    static func minimumSide(_ tokens: BadgeTokens, density: Theme.Density, textScale: CGFloat) -> CGFloat {
        growth.scaled(density.length(tokens.minimumSide ?? 18, on: .twoPoint), textScale: textScale)
    }

    /// The space above and below a badge's words in `spacing`, while caption type is drawn at `typeScale` times its
    /// default size (``TypeScale``): none on one line, where the badge's least side leaves room, and where they wrap,
    /// at accessibility text sizes, the room ``TextMarkRoom`` keeps, grown with the type, so the marks Devanagari,
    /// Tamil and Telugu draw above and below the line stay on the badge's fill.
    static func verticalPadding(stacksContent: Bool, spacing: Spacing, typeScale: CGFloat) -> CGFloat {
        stacksContent ? TextMarkRoom.room(spacing: spacing, textScale: typeScale) : 0
    }

    /// How large a count badge grows for a moment as its count changes, unless its tokens say otherwise: a small grow.
    /// ``BadgeCountMotion`` decides when it grows.
    static let changeScale: CGFloat = 1.15
}

/// What a count badge shows.
enum BadgeCount: Hashable {
    /// Nothing: the count is zero or less.
    case hidden
    /// The count itself.
    case exact(Int)
    /// The largest count shown, with a plus sign.
    case overflow(maximum: Int)

    /// The number it shows: the count, the maximum, or 0 for nothing.
    var shown: Int {
        switch self {
        case .hidden: 0
        case .exact(let count): count
        case .overflow(let maximum): maximum
        }
    }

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
