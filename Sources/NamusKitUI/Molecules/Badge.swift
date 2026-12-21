import SwiftUI

/// A small mark with a count, a short label or a symbol, such as unread messages, "New" or "@" for a mention: a
/// capsule, or a rounded rectangle where the theme's controls are.
///
/// A count of zero or less shows nothing; a count above `maximum` shows "99+" and VoiceOver says "More than 99".
/// A discount shows "50% off", rounded down to a whole percent, and nothing under 1%. A symbol badge shows one SF
/// Symbol, such as a crown or a star. The badge is drawn in its tone's fill, or in neutral colours where
/// `badgeProminence` is decreased (for example, a muted conversation). Its words stay on one line, and wrap at the
/// accessibility text sizes rather than being cut short.
///
/// When its count changes, its digits roll to the new count, up or down as it moves, and it grows for a moment, in
/// the theme's quick motion; where Reduce Motion is on, or the theme's motion is reduced, the count changes in place.
/// `badgeTransition(.none)` keeps the badges of a part of an app still, and ``BadgeTokens`` set how much they grow. A
/// count badge comes and goes with the change that shows or hides it: where that change is animated, it arrives grown
/// and settles, or fades where motion is reduced.
///
/// ```swift
/// Badge(count: unread)
/// Badge("New", tone: .success)
/// Badge(discount: product.price.discountFraction(from: product.mrp))
/// Badge(count: unread).badgeProminence(.decreased)
/// Badge("Mentioned", systemImage: "at")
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
///   ``ActionTile``'s count, ``AddressCard``, ``FilterBar``, ``JumpButton``, ``PaymentMethodRow``, ``PriceLabel``,
///   ``PhotoSlotGrid``'s main photo,
///   ``IconButton``'s count,
///   ``PromotionList``'s Applied,
///   ``InstallmentPlanPicker``'s No interest,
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
    @TextScale(relativeTo: .caption) private var textScale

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
        .kit(LocalizedStringResource(
            "\(percent) percent off",
            bundle: #bundle,
            comment: "VoiceOver's reading of a badge's discount, such as 50 percent off."
        ))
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
    /// from one to the other; it grows for a moment as the count changes, and arrives grown where its arrival is
    /// animated.
    private func counted(_ count: BadgeCount) -> some View {
        let moves = transition.moves
        let scale = BadgeMetrics.changeScale(theme.components.badge, motion: theme.motion, transition: transition)
        let motion = theme.motion
        return capsule(Self.countText(count))
            .motionNumberChange(Double(count.shown), rolls: moves)
            .animation(moves ? motion.animation(.quick) : nil, value: count)
            .phaseAnimator(BadgeGrowth.allCases, trigger: count) { content, phase in
                content.scaleEffect(phase == .grown ? scale : 1)
            } animation: { _ in
                motion.animation(.quick)
            }
            .motionTransition(.scale(scale).combined(with: .opacity))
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
        let palette = theme.palette
        let isMuted = prominence == .decreased
        let minimumSide = BadgeMetrics.minimumSide(density: theme.density, textScale: textScale)
        return content
            .textLook(.markLabel)
            .lineLimit(theme.labelLineLimit)
            .foregroundStyle(isMuted ? palette.secondaryText : palette[tone].onFill)
            .padding(.horizontal, theme.spacing.xSmall + theme.spacing.xxSmall)
            .padding(
                .vertical,
                BadgeMetrics.verticalPadding(stacksContent: theme.stacksContent, spacing: theme.spacing)
            )
            .frame(minWidth: minimumSide, minHeight: minimumSide)
            .background(isMuted ? palette.fill : palette[tone].fill, in: theme.corners.smallControl)
            .viewAccessibility(accessibility)
    }
}

/// A badge's size.
enum BadgeMetrics {
    /// The side a badge is at least, at the regular density and the default text size, so a one-digit count sits in
    /// a circle where the theme's controls are capsules.
    static let minimumSide: CGFloat = 18
    /// How far that side grows with the caption's text size: with the text, up to twice, as indicator dots do. The
    /// badge's words grow on past it, and the badge with them.
    static let growth = DynamicTypeGrowth.twice

    /// The side a badge is at least at `density`, while caption text is drawn at `textScale` times its default size:
    /// scaled by the density onto the 2-point grid, then grown with the text, in whole points.
    static func minimumSide(density: Theme.Density, textScale: CGFloat) -> CGFloat {
        growth.scaled(Spacing.onGrid(minimumSide * density.scale), textScale: textScale)
    }

    /// The space above and below a badge's words: none on one line, where the badge's least side leaves room, and the
    /// smallest spacing where they wrap, at accessibility text sizes, so the marks Devanagari, Tamil and Telugu draw
    /// above and below the line stay on the badge's fill.
    static func verticalPadding(stacksContent: Bool, spacing: Spacing) -> CGFloat {
        stacksContent ? spacing.xxSmall : 0
    }

    /// How large a count badge grows for a moment as its count changes, unless its tokens say otherwise: a small grow.
    static let changeScale: CGFloat = 1.15

    /// How large a count badge with `tokens` grows as its count changes, in `motion`, for `transition`: the tokens'
    /// scale, or the kit's, never below 1; and 1, no grow, where motion is reduced or the badge doesn't move.
    static func changeScale(
        _ tokens: BadgeTokens,
        motion: Theme.MotionStyle,
        transition: BadgeTransition
    ) -> CGFloat {
        guard transition.moves, !motion.fadesTransitions else { return 1 }
        let scale = tokens.changeScale ?? changeScale
        return scale.isNaN ? 1 : max(scale, 1)
    }
}

/// Where a count badge is in the grow its count's change starts: at rest, then grown, then at rest again.
enum BadgeGrowth: CaseIterable {
    /// Its own size.
    case resting
    /// Grown by its change scale.
    case grown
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
