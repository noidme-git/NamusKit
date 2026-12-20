import NamusKitCore
import SwiftUI

/// Offers on a purchase, such as bank card discounts, coupons and cashback, on a card under a header: each with what
/// it gives, its code to copy, its terms on request, and whether it applies to the order.
///
/// The app passes the offers as ``Promotion``s in its own words, in the order they show, and how many show at first;
/// the header's Show all reveals the rest. An offer with a code shows it as ``CopyableText``, which people copy to
/// enter at checkout; one with terms shows View terms, which opens them under it. An offer in use says "Applied" in a
/// badge; one that can't be used yet shows the app's reason, such as "Add ₹200 more to use this coupon", over a bar
/// filled with the app's progress where it gives one, as a ``ThresholdNote``. The kit works out no discount and checks
/// no code: applying a code is a ``CouponField``'s.
///
/// ```swift
/// PromotionList("Offers", promotions: offers, collapsedCount: 2)
/// ```
///
/// - States: collapsed, with Show all, or every offer shown; each offer applicable, applied, or not yet, with or
///   without progress; terms closed or open.
/// - Interactions: Show all; copy a code; View terms.
///
/// VoiceOver reads the title as a heading with Show all after it, then each offer as one element, its title, detail
/// and status in order, then its code as a button that copies, then View terms; Show all moves VoiceOver to the first
/// offer it reveals, and View terms to the terms. Every part starts at the leading edge, so it mirrors in right-to-left
/// languages, and wraps at every text size. The space around and between the offers comes from
/// ``PromotionListTokens``.
///
/// It writes to the log under "ui.promotion-list", at info: Show all, with how many offers it revealed, and View
/// terms, with the offer's place. Never an offer's words, code or identifier: a code's copy writes its own, as
/// ``CopyableText`` does.
///
/// Don't use it to enter a code: that's a ``CouponField``. Don't use it for a single offer in a banner: that's a
/// banner with the app's words.
///
/// - Made of: a ``SectionHeader``, an ``Icon`` and the offer's words in text roles, a ``Badge`` or a
///   ``ThresholdNote`` for its status, a ``CopyableText``, an ``ExpandableText`` for its terms, and ``Separator``s, on
///   the card surface.
/// - Used by: an app's product pages, carts and checkouts.
public struct PromotionList: View {
    private let title: Text
    private let promotions: [Promotion]
    private let collapsedCount: Int?

    /// Creates a list of offers titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the offers are, such as "Offers".
    ///   - promotions: The offers, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all, 2 by default; nil for all of them.
    public init(_ titleKey: LocalizedStringKey, promotions: [Promotion], collapsedCount: Int? = 2) {
        self.init(Text(titleKey), promotions: promotions, collapsedCount: collapsedCount)
    }

    /// Creates a list of offers titled by a localized string resource.
    @_disfavoredOverload
    public init(_ titleResource: LocalizedStringResource, promotions: [Promotion], collapsedCount: Int? = 2) {
        self.init(Text(titleResource), promotions: promotions, collapsedCount: collapsedCount)
    }

    /// Creates a list of offers titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(_ title: Title, promotions: [Promotion], collapsedCount: Int? = 2) {
        self.init(Text(title), promotions: promotions, collapsedCount: collapsedCount)
    }

    /// Creates a list of offers titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the offers are.
    ///   - promotions: The offers, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all, 2 by default; nil for all of them.
    public init(_ title: Text, promotions: [Promotion], collapsedCount: Int? = 2) {
        self.title = title
        self.promotions = promotions
        self.collapsedCount = collapsedCount
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var isShowingAll = false
    @State private var openedTerms: Set<Promotion.ID> = []
    /// The part VoiceOver is moved to: the first offer Show all revealed, or the terms View terms opened.
    @AccessibilityFocusState private var focused: PromotionListFocus?

    /// The list.
    public var body: some View {
        let metrics = PromotionListMetrics(theme.components.promotionList, in: theme)
        let events = PromotionListEvents(log: log)
        let hidden = PromotionListLook.hiddenCount(
            promotions,
            collapsedCount: collapsedCount,
            isShowingAll: isShowingAll
        )
        VStack(alignment: .leading, spacing: metrics.rowSpacing) {
            SectionHeader(title, actionTitle: hidden > 0 ? Text(KitWords.showAll) : nil) {
                PromotionListLook.showAll($isShowingAll, revealing: hidden, motion: theme.motion, events: events)
            }
            let shown = PromotionListLook.shown(
                promotions,
                collapsedCount: collapsedCount,
                isShowingAll: isShowingAll
            )
            ForEach(Array(shown.enumerated()), id: \.element.id) { index, promotion in
                if index > 0 {
                    Separator()
                }
                offer(promotion, events: events)
            }
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .onChange(of: isShowingAll) { _, isShowingAll in
            guard isShowingAll,
                  let first = PromotionListLook.firstRevealed(promotions, collapsedCount: collapsedCount) else {
                return
            }
            focused = .offer(first)
        }
    }

    /// One offer: its symbol, then its words and status as one element, its code, and its terms or View terms.
    private func offer(_ promotion: Promotion, events: PromotionListEvents) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
            Icon(systemImage: PromotionListLook.symbol, coloring: .accent)
                .viewAccessibility(.hidden)
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                PromotionWords(promotion: promotion)
                    .viewAccessibility(PromotionListLook.offerAccessibility)
                    .accessibilityFocused($focused, equals: .offer(promotion.id))
                if let code = promotion.code {
                    CopyableText(code)
                }
                if let terms = promotion.terms, openedTerms.contains(promotion.id) {
                    ExpandableText(terms)
                        .textRole(.secondary)
                        .accessibilityFocused($focused, equals: .terms(promotion.id))
                } else if PromotionListLook.offersTerms(promotion, opened: openedTerms) {
                    Button {
                        PromotionListLook.openTerms(
                            of: promotion.id,
                            in: promotions,
                            opened: $openedTerms,
                            motion: theme.motion,
                            events: events
                        )
                        focused = .terms(promotion.id)
                    } label: {
                        Text(PromotionListLook.viewTermsWords)
                    }
                    .buttonStyle(TextButtonStyle())
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// The part of a list of offers VoiceOver is moved to.
private enum PromotionListFocus: Hashable {
    /// The offer with this identifier, first of those Show all revealed.
    case offer(Promotion.ID)
    /// The terms of the offer with this identifier, which View terms opened.
    case terms(Promotion.ID)
}

/// An offer's words: what it gives, more about it, and whether it applies to the order.
private struct PromotionWords: View {
    let promotion: Promotion

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            promotion.title
                .textRole(.headline)
                .fixedSize(horizontal: false, vertical: true)
            if let detail = promotion.detail {
                detail
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            switch (PromotionListLook.status(of: promotion.status), promotion.status) {
            case (.applied, _):
                Badge(Text(KitWords.applied), tone: .success)
            case (.threshold(let progress), .ineligible(let reason, _)):
                ThresholdNote(reason, progress: progress)
            case (.reason, .ineligible(let reason, _)):
                reason
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            default:
                EmptyView()
            }
        }
    }
}

#Preview("Promotion list") {
    ThemesPreview {
        PromotionList(
            String("Offers"),
            promotions: [
                Promotion(id: "bank", title: Text(verbatim: "10% off with select bank cards"), status: .applied),
                Promotion(
                    id: "save",
                    title: Text(verbatim: "₹200 off orders over ₹999"),
                    code: "SAVE200",
                    terms: Text(verbatim: "Once for each account."),
                    status: .ineligible(reason: Text(verbatim: "Add ₹200 more to use this coupon"), progress: 0.8)
                )
            ]
        )
        .frame(width: 360)
    }
}
