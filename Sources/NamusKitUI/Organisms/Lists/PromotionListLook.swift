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
        /// "Used", in a neutral badge: the person used it already.
        case used
        /// "Expired", in a neutral badge: the moment it was valid until has passed.
        case expired
    }

    /// A list's offers as it draws them: those that can still be used, in the order drawn, and those used or expired,
    /// in the app's order, which come last.
    struct Arrangement: Equatable {
        /// The offers that can still be used: those in no group first, then each group's, the groups in the order
        /// their first offers come, each group's offers in the app's order.
        let live: [Promotion]
        /// The offers used or expired, in the app's order.
        let ended: [Promotion]

        /// The offers in the order Show all counts them: those that can still be used, then, unless a closed section
        /// of their own holds them (`endedInSection`), those used or expired.
        func ordered(endedInSection: Bool) -> [Promotion] {
            endedInSection ? live : live + ended
        }
    }

    /// One run of offers under one heading: the app's group title, or nil for the offers in no group, which the
    /// list's own title heads.
    struct OfferGroup: Identifiable {
        /// The identifier of the offer that starts the run, so the run keeps its views, and what they hold, such as a
        /// code just copied or terms opened, while offers before it come and go: it stays while that offer leads the
        /// run, and Show all only adds runs after it.
        let id: Promotion.ID
        /// The app's group title; nil for the offers in no group.
        let title: Text?
        /// Its offers, in the order drawn.
        let promotions: [Promotion]
    }

    /// Whether an offer with `status` ended: used, or past the moment it was valid until.
    static func isEnded(_ status: Promotion.Status) -> Bool {
        switch status {
        case .used, .expired: true
        case .applicable, .applied, .ineligible: false
        }
    }

    /// `promotions` as the list draws them: those that can still be used, grouped under the app's titles, then those
    /// used or expired.
    static func arranged(_ promotions: [Promotion]) -> Arrangement {
        let live = promotions.filter { !isEnded($0.status) }
        var titles: [Text?] = [nil]
        for promotion in live where !titles.contains(promotion.group) {
            titles.append(promotion.group)
        }
        let ordered = titles.flatMap { title in live.filter { $0.group == title } }
        return Arrangement(live: ordered, ended: promotions.filter { isEnded($0.status) })
    }

    /// The runs of `shown`, offers in the order drawn, under one heading each, in order: a run for each change of
    /// group.
    static func groups(of shown: some Collection<Promotion>) -> [OfferGroup] {
        var groups: [OfferGroup] = []
        for promotion in shown {
            if let last = groups.last, last.title == promotion.group {
                groups[groups.count - 1] = OfferGroup(
                    id: last.id,
                    title: last.title,
                    promotions: last.promotions + [promotion]
                )
            } else {
                groups.append(OfferGroup(id: promotion.id, title: promotion.group, promotions: [promotion]))
            }
        }
        return groups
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

    /// What an offer with `status` shows of it.
    static func status(of status: Promotion.Status) -> StatusShown {
        switch status.resolved {
        case .applicable: .nothing
        case .used: .used
        case .expired: .expired
        case .applied: .applied
        case .ineligible(_, let progress?): .threshold(progress)
        case .ineligible(_, nil): .reason
        }
    }

    /// How an offer's title looks: in the headline role, and once the offer ended, in the palette's quieter text
    /// colour, as its detail and its day already are, so it reads as past and keeps the contrast every text colour
    /// holds, where fading it wouldn't.
    static func titleLook(isEnded: Bool) -> TextLook {
        TextLook(.headline, coloring: isEnded ? .secondary : nil)
    }

    /// What VoiceOver hears of an offer's words: one element, its title, detail and status in order, read before its
    /// code, which is a button of its own.
    static let offerAccessibility = ViewAccessibility(element: .combined)

    /// What VoiceOver hears of the line under an offer whose Apply failed: the kit's words, "Couldn't do that. Try
    /// again.", read inside the offer's one element, after its status, as the screen shows them.
    static let failureAccessibility = ViewAccessibility.reading(.kit(KitWords.couldNotDoThat))

    /// The symbol of an offer: before each offer in the list, and before a cart row's offers note.
    static let symbol = "tag"

    /// The day an offer is valid till, such as "31 Dec", in `locale`, `calendar` and `timeZone`: the environment's,
    /// so the app's moment shows as the day it is where the person is.
    static func validityStyle(locale: Locale, calendar: Calendar, timeZone: TimeZone) -> Date.FormatStyle {
        var zoned = calendar
        zoned.timeZone = timeZone
        return Date.FormatStyle(locale: locale, calendar: zoned, timeZone: timeZone).day().month(.abbreviated)
    }

    /// "Valid till 31 Dec": the last day an offer can be used, as the app gives it, written in `style`.
    static func validTillWords(_ date: Date, style: Date.FormatStyle) -> LocalizedStringResource {
        LocalizedStringResource(
            "Valid till \(date, format: style)",
            bundle: #bundle,
            comment: """
                Under an offer on a purchase, such as a coupon or a bank card discount: the last day it can be used, \
                such as Valid till 31 Dec.
                """
        )
    }

    /// "Used": the badge on an offer the person used already, as far as it may be used. Keyed: an adjective about the
    /// offer, which other languages may make agree with it.
    static var usedWords: LocalizedStringResource {
        LocalizedStringResource(
            "promotion-list.used",
            defaultValue: "Used",
            bundle: #bundle,
            comment: """
                A badge on an offer on a purchase, such as a coupon, that the person already used as far as it may be \
                used. An adjective about the offer.
                """
        )
    }

    /// "Expired": the badge on an offer whose last day to be used has passed. Keyed: an adjective about the offer,
    /// where a request's or a profile's "Expired" is about them.
    static var expiredWords: LocalizedStringResource {
        LocalizedStringResource(
            "promotion-list.expired",
            defaultValue: "Expired",
            bundle: #bundle,
            comment: """
                A badge on an offer on a purchase, such as a coupon, whose last day to be used has passed. An \
                adjective about the offer.
                """
        )
    }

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
/// View terms, Apply and Remove, with the offer's place, and an Apply that failed, with its place and the error. Never
/// an offer's words, code or identifier.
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

    /// A person asked to apply the offer at `index`.
    func applyTapped(index: Int) {
        log.info("applyTapped index=\(index)")
    }

    /// A person removed the offer at `index`, in use on the order.
    func removed(index: Int) {
        log.info("removed index=\(index)")
    }

    /// The app couldn't apply the offer at `index`, for `error`.
    func applyFailed(index: Int, error: any Error) {
        log.error("applyFailed index=\(index) error=\(error)")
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
