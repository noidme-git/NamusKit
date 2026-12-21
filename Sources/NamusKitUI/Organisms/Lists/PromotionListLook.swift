import NamusKitCore
import SwiftUI

/// What a list of offers shows and does, worked out from its offers: which show, what each says of its status, the
/// words it adds, and what Show all and View terms change and write.
enum PromotionListLook {
    /// What an offer shows of whether it applies to the order.
    enum StatusShown: Equatable {
        /// Nothing: it can be used.
        case nothing
        /// "Applied", in a badge: it's in use.
        case applied
        /// The app's reason it can't be used yet, as words.
        case reason
        /// The app's reason over a bar filled this far, from 0 to 1, in a threshold note.
        case threshold(Double)
    }

    /// The offers shown: the first `collapsedCount` of `promotions` until a person shows all, else every one.
    static func shown(_ promotions: [Promotion], collapsedCount: Int?, isShowingAll: Bool) -> ArraySlice<Promotion> {
        guard let collapsedCount, !isShowingAll else { return promotions[...] }
        return promotions.prefix(max(collapsedCount, 0))
    }

    /// How many of `promotions` aren't shown yet.
    static func hiddenCount(_ promotions: [Promotion], collapsedCount: Int?, isShowingAll: Bool) -> Int {
        promotions.count - shown(promotions, collapsedCount: collapsedCount, isShowingAll: isShowingAll).count
    }

    /// The offer VoiceOver moves to once Show all reveals the rest: the first that was hidden, since the button that
    /// held the focus goes; nil where none was.
    static func firstRevealed(_ promotions: [Promotion], collapsedCount: Int?) -> Promotion.ID? {
        let shownCollapsed = shown(promotions, collapsedCount: collapsedCount, isShowingAll: false).count
        return promotions.indices.contains(shownCollapsed) ? promotions[shownCollapsed].id : nil
    }

    /// What Show all does: writes it with how many offers it reveals, then shows them all in the standard motion of
    /// `motion`.
    static func showAll(
        _ isShowingAll: Binding<Bool>,
        revealing count: Int,
        motion: Theme.MotionStyle,
        events: PromotionListEvents
    ) {
        events.expanded(revealing: count)
        withAnimation(motion.animation(.standard)) {
            isShowingAll.wrappedValue = true
        }
    }

    /// What View terms does for the offer `id`: writes it with the offer's place among `promotions`, then shows its
    /// terms in the standard motion of `motion`.
    static func openTerms(
        of id: Promotion.ID,
        in promotions: [Promotion],
        opened: Binding<Set<Promotion.ID>>,
        motion: Theme.MotionStyle,
        events: PromotionListEvents
    ) {
        guard let index = promotions.firstIndex(where: { $0.id == id }) else { return }
        events.termsOpened(index: index)
        withAnimation(motion.animation(.standard)) {
            _ = opened.wrappedValue.insert(id)
        }
    }

    /// Whether `promotion` offers View terms: it has terms, not shown yet.
    static func offersTerms(_ promotion: Promotion, opened: Set<Promotion.ID>) -> Bool {
        promotion.terms != nil && !opened.contains(promotion.id)
    }

    /// What an offer with `status` shows of it. A used or expired offer shows nothing of it yet.
    static func status(of status: Promotion.Status) -> StatusShown {
        switch status.resolved {
        case .applicable, .used, .expired: .nothing
        case .applied: .applied
        case .ineligible(_, let progress?): .threshold(progress)
        case .ineligible(_, nil): .reason
        }
    }

    /// What VoiceOver hears of an offer's words: one element, its title, detail and status in order, read before its
    /// code, which is a button of its own.
    static let offerAccessibility = ViewAccessibility(element: .combined)

    /// The symbol of an offer: before each offer in the list, and before a cart row's offers note.
    static let symbol = "tag"

    /// "View terms": the button under an offer that shows its terms.
    static var viewTermsWords: LocalizedStringResource {
        LocalizedStringResource(
            "View terms",
            bundle: #bundle,
            comment: "The button under an offer, such as a bank discount or a coupon, that shows its terms."
        )
    }
}

/// What a list of offers writes to the log, under "ui.promotion-list": Show all, with how many offers it revealed,
/// and View terms, with the offer's place. Never an offer's words, code or identifier.
struct PromotionListEvents {
    /// The log category offer lists write under.
    static let category = "ui.promotion-list"

    private let log: Log

    /// Events written to `log`, under the list's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person showed every offer, revealing `count` more.
    func expanded(revealing count: Int) {
        log.info("expanded revealing=\(count)")
    }

    /// A person opened the terms of the offer at `index`.
    func termsOpened(index: Int) {
        log.info("termsOpened index=\(index)")
    }
}

/// How a list of offers spaces its parts, from its tokens in a theme.
struct PromotionListMetrics: Hashable {
    /// The space around the header and the offers, inside the card.
    let padding: CGFloat
    /// The space between the header and each offer, either side of the separators.
    let rowSpacing: CGFloat

    /// The metrics of a list of offers with `tokens` in `theme`.
    init(_ tokens: PromotionListTokens, in theme: ResolvedTheme) {
        padding = TokenSafety.spacing(tokens.padding, in: theme, standard: theme.spacing.medium)
        rowSpacing = TokenSafety.spacing(tokens.rowSpacing, in: theme, standard: theme.spacing.small)
    }
}
