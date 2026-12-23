import NamusKitCore
import SwiftUI

/// Offers on a purchase, such as bank card discounts, coupons and cashback, on a card under a header: each with what
/// it gives, its code to copy, its terms on request, whether it applies to the order, and, where the app does them,
/// Apply and Remove.
///
/// The app passes the offers as ``Promotion``s in its own words, in the order they show, and how many show at first;
/// the header's Show all reveals the rest. Offers the app puts in a group show under the group's title, after those in
/// none, each group where its first offer comes. An offer with a code shows it as ``CopyableText``, which people copy
/// to enter at checkout; one with terms shows View terms, which opens them under it; one with an end says "Valid till"
/// and its day, where the person is. An offer in use says "Applied" in a badge; one that can't be used yet shows the
/// app's reason, such as "Add ₹200 more to use this coupon", over a bar filled with the app's progress where it gives
/// one, as a ``ThresholdNote``. Offers used or expired come last, their words in the quieter text colour and their
/// symbol faded, with a "Used" or "Expired" badge and no code, terms or action: in a closed section under the app's
/// title where it gives one, else after the rest.
///
/// Where the app applies offers, one that can be used shows Apply, or the app's own word for it; where the app removes
/// them, one in use shows Remove. Each is the app's async work, on one offer at a time: its button waits, with a
/// spinner in its word's place, and the others wait with it. An Apply that throws says "Couldn't do that. Try again."
/// under the offer, until another starts or the app changes the offer. The kit works out no discount and checks no
/// code: typing a code in is a ``CouponField``'s.
///
/// ```swift
/// PromotionList(
///     "Offers",
///     promotions: offers,
///     endedTitle: Text("Used and expired"),
///     onApply: { try await order.apply(offer: $0) },
///     onRemove: { await order.remove(offer: $0) }
/// )
/// ```
///
/// - States: collapsed, with Show all, or every offer shown; each offer applicable, applied, not yet, with or without
///   progress, used or expired; its Apply or Remove waiting, or failed; terms closed or open; the section of offers
///   that ended closed or open.
/// - Interactions: Show all; copy a code; View terms; Apply; Remove; open the offers that ended.
///
/// VoiceOver reads the title as a heading with Show all after it, and each group's title as a heading; then each offer
/// as one element, its title, detail, day, status and any failure in order, then its code as a button that copies, its
/// Apply or its Remove, each named by its word and the offer, then View terms. Show all moves VoiceOver to the first
/// offer it reveals, View terms to the terms, and an Apply or Remove that went through to its offer, since the button
/// went with it. Apply and Remove give "In progress" as their value while the app works, announced once as they start,
/// and a failure is announced once. The app's work runs to its end even where the list goes first, as when the person
/// goes back, and the list tells how it went only while it's there. Every part starts at the leading edge, so it
/// mirrors in right-to-left languages, and wraps at every text size. The space around and between the offers comes from
/// ``PromotionListTokens``.
///
/// It writes to the log under "ui.promotion-list": at info, Show all, with how many offers it revealed, and View terms,
/// Apply and Remove, with the offer's place; at error, an Apply that failed, with its place and the error. Never an
/// offer's words, code or identifier: a code's copy writes its own, as ``CopyableText`` does, and so does the section
/// of offers that ended, as a ``DisclosureRow``.
///
/// Don't use it to enter a code: that's a ``CouponField``. Don't use it for a single offer in a banner: that's a
/// banner with the app's words.
///
/// - Made of: ``SectionHeader``s, an ``Icon`` and the offer's words in text roles, a ``Badge`` or a ``ThresholdNote``
///   for its status, its ``CopyableText`` and its Apply or Remove in a ``FlowStack``, an ``ExpandableText`` for its
///   terms, a ``DisclosureRow`` for the offers that ended, and ``Separator``s, on the card surface.
/// - Used by: an app's product pages, carts and checkouts.
public struct PromotionList: View {
    private let title: Text
    private let promotions: [Promotion]
    private let collapsedCount: Int?
    private let endedTitle: Text?
    private let applyTitle: Text?
    private let actions: PromotionListActions

    /// Creates a list of offers titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the offers are, such as "Offers".
    ///   - promotions: The offers, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all, 2 by default; nil for all of them.
    ///   - endedTitle: The title of the closed section that holds the offers used or expired, such as "Used and
    ///     expired"; nil, the default, shows them last, open.
    ///   - applyTitle: Apply's words where the app has its own, such as "Clip"; nil, the default, for "Apply".
    ///   - onApply: How the app applies an offer that can be used, by its identifier; throw to say it couldn't, or
    ///     `CancellationError` where the app stopped it itself, which isn't a failure. It runs to its end even where
    ///     the list goes first. Nil, the default, shows no Apply.
    ///   - onRemove: How the app takes an offer in use off the order, by its identifier. Nil, the default, shows no
    ///     Remove.
    public init(
        _ titleKey: LocalizedStringKey,
        promotions: [Promotion],
        collapsedCount: Int? = 2,
        endedTitle: Text? = nil,
        applyTitle: Text? = nil,
        onApply: (@MainActor (Promotion.ID) async throws -> Void)? = nil,
        onRemove: (@MainActor (Promotion.ID) async -> Void)? = nil
    ) {
        self.init(
            Text(titleKey),
            promotions: promotions,
            collapsedCount: collapsedCount,
            endedTitle: endedTitle,
            applyTitle: applyTitle,
            onApply: onApply,
            onRemove: onRemove
        )
    }

    /// Creates a list of offers titled by a localized string resource.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        promotions: [Promotion],
        collapsedCount: Int? = 2,
        endedTitle: Text? = nil,
        applyTitle: Text? = nil,
        onApply: (@MainActor (Promotion.ID) async throws -> Void)? = nil,
        onRemove: (@MainActor (Promotion.ID) async -> Void)? = nil
    ) {
        self.init(
            Text(titleResource),
            promotions: promotions,
            collapsedCount: collapsedCount,
            endedTitle: endedTitle,
            applyTitle: applyTitle,
            onApply: onApply,
            onRemove: onRemove
        )
    }

    /// Creates a list of offers titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        promotions: [Promotion],
        collapsedCount: Int? = 2,
        endedTitle: Text? = nil,
        applyTitle: Text? = nil,
        onApply: (@MainActor (Promotion.ID) async throws -> Void)? = nil,
        onRemove: (@MainActor (Promotion.ID) async -> Void)? = nil
    ) {
        self.init(
            Text(title),
            promotions: promotions,
            collapsedCount: collapsedCount,
            endedTitle: endedTitle,
            applyTitle: applyTitle,
            onApply: onApply,
            onRemove: onRemove
        )
    }

    /// Creates a list of offers titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What the offers are.
    ///   - promotions: The offers, in the order they show.
    ///   - collapsedCount: How many show until a person asks for all, 2 by default; nil for all of them.
    ///   - endedTitle: The title of the closed section that holds the offers used or expired; nil, the default, shows
    ///     them last, open.
    ///   - applyTitle: Apply's words where the app has its own; nil, the default, for "Apply".
    ///   - onApply: How the app applies an offer that can be used; throw to say it couldn't, or `CancellationError`
    ///     where the app stopped it itself, which isn't a failure. It runs to its end even where the list goes first.
    ///     Nil, the default, shows no Apply.
    ///   - onRemove: How the app takes an offer in use off the order. Nil, the default, shows no Remove.
    public init(
        _ title: Text,
        promotions: [Promotion],
        collapsedCount: Int? = 2,
        endedTitle: Text? = nil,
        applyTitle: Text? = nil,
        onApply: (@MainActor (Promotion.ID) async throws -> Void)? = nil,
        onRemove: (@MainActor (Promotion.ID) async -> Void)? = nil
    ) {
        self.title = title
        self.promotions = promotions
        self.collapsedCount = collapsedCount
        self.endedTitle = endedTitle
        self.applyTitle = applyTitle
        actions = PromotionListActions(apply: onApply, remove: onRemove)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var isShowingAll = false
    @State private var openedTerms: Set<Promotion.ID> = []
    /// Which offer the app works on, and which failed.
    @State private var work = PromotionListWork()
    /// The app's work on that offer, or ended and not yet told; nil while it works on none.
    @State private var running: Task<AwaitedWork.Ending, Never>?
    /// The part VoiceOver is moved to: the first offer Show all revealed, the terms View terms opened, or an offer
    /// whose Apply or Remove went through, whose button went with it.
    @AccessibilityFocusState private var focused: PromotionListFocus?

    /// The list.
    public var body: some View {
        let metrics = PromotionListMetrics(theme.components.promotionList, in: theme)
        let events = PromotionListEvents(log: log)
        let arrangement = PromotionListLook.arranged(promotions)
        let ordered = arrangement.ordered(endedInSection: endedTitle != nil)
        let hidden = PromotionListLook.hiddenCount(ordered, collapsedCount: collapsedCount, isShowingAll: isShowingAll)
        VStack(alignment: .leading, spacing: metrics.rowSpacing) {
            SectionHeader(title, actionTitle: hidden > 0 ? Text(KitWords.showAll) : nil) {
                PromotionListLook.showAll($isShowingAll, revealing: hidden, motion: theme.motion, events: events)
            }
            let shown = PromotionListLook.shown(ordered, collapsedCount: collapsedCount, isShowingAll: isShowingAll)
            let live = shown.prefix(arrangement.live.count)
            ForEach(PromotionListLook.groups(of: live)) { group in
                if let groupTitle = group.title {
                    SectionHeader(groupTitle)
                }
                offers(group.promotions, events: events)
            }
            ended(
                Array(shown.dropFirst(arrangement.live.count)),
                of: arrangement.ended,
                afterLive: !live.isEmpty,
                metrics: metrics,
                events: events
            )
        }
        .padding(metrics.padding)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
        .onChange(of: isShowingAll) { _, isShowingAll in
            guard isShowingAll, let first = PromotionListLook.firstRevealed(ordered, collapsedCount: collapsedCount)
            else { return }
            focused = .offer(first)
        }
        .onChange(of: promotions) { old, new in
            work.promotionsChanged(from: old, to: new)
        }
        .onOutcome(of: $running) { ending in
            ended(ending)
        }
    }

    /// `promotions`, one after another, with a separator between each two.
    private func offers(_ promotions: [Promotion], events: PromotionListEvents) -> some View {
        ForEach(Array(promotions.enumerated()), id: \.element.id) { index, promotion in
            if index > 0 {
                Separator()
            }
            offer(promotion, events: events)
        }
    }

    /// The offers used or expired, last, after a separator where offers that can still be used show before them
    /// (`afterLive`): all of them, `ended`, in a closed section under the app's title; or, without one, those Show all
    /// lets show, `shown`, open.
    @ViewBuilder
    private func ended(
        _ shown: [Promotion],
        of ended: [Promotion],
        afterLive: Bool,
        metrics: PromotionListMetrics,
        events: PromotionListEvents
    ) -> some View {
        if let endedTitle, !ended.isEmpty {
            if afterLive {
                Separator()
            }
            DisclosureRow(endedTitle) {
                VStack(alignment: .leading, spacing: metrics.rowSpacing) {
                    offers(ended, events: events)
                }
            }
        } else if endedTitle == nil, !shown.isEmpty {
            if afterLive {
                Separator()
            }
            offers(shown, events: events)
        }
    }

    /// One offer: its symbol, then its words and status as one element, its code and its Apply or Remove, and its
    /// terms or View terms. One that ended has its symbol faded, as a mark with no words, its words quieter, and no
    /// code, terms or action.
    private func offer(_ promotion: Promotion, events: PromotionListEvents) -> some View {
        let isEnded = PromotionListLook.isEnded(promotion.status)
        let action = actions.action(for: promotion)
        return HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
            Icon(systemImage: PromotionListLook.symbol, coloring: .accent)
                .opacity(isEnded ? theme.opacities.disabled : 1)
                .viewAccessibility(.hidden)
            VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
                PromotionWords(promotion: promotion, hasFailed: work.failed == promotion.id)
                    .viewAccessibility(PromotionListLook.offerAccessibility)
                    .accessibilityFocused($focused, equals: .offer(promotion.id))
                if !isEnded {
                    if promotion.code != nil || action != nil {
                        FlowStack(spacing: \.small) {
                            if let code = promotion.code {
                                CopyableText(code)
                            }
                            if let action {
                                PromotionActionButton(
                                    action: action,
                                    promotion: promotion,
                                    applyTitle: applyTitle ?? Text(KitWords.apply),
                                    isWorking: work.working == promotion.id,
                                    isBusy: work.isWorking
                                ) { chosen in
                                    start(chosen, of: promotion.id, events: events)
                                }
                            }
                        }
                    }
                    terms(of: promotion, events: events)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    /// An offer's terms where they're open, else View terms where it has terms.
    @ViewBuilder
    private func terms(of promotion: Promotion, events: PromotionListEvents) -> some View {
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

    /// Starts `action` on the offer `id` through the app, as it works on no other, and announces "In progress": to its
    /// end, whatever becomes of the list (``AwaitedWork/start(_:)``).
    private func start(_ action: PromotionListAction, of id: Promotion.ID, events: PromotionListEvents) {
        guard PromotionListLook.start(action, of: id, in: promotions, work: &work, events: events),
              let pending = work.pending
        else { return }
        InProgressAnnouncement.announce(in: locale, through: announcer)
        running = AwaitedWork.start { [actions] in
            await actions.perform(pending, events: events)
        }
    }

    /// The app's work on an offer ended as `ending` says, told while the list is there: once it went, VoiceOver moves
    /// to the offer, whose button went with it; a failure is said under the offer's words and announced; work the app
    /// cancelled itself does neither.
    private func ended(_ ending: AwaitedWork.Ending) {
        let offer = work.working
        work.end(ending)
        switch ending {
        case .went:
            if let offer {
                focused = .offer(offer)
            }
        case .failed: FailureAnnouncement.announce(in: locale, through: announcer)
        case .cancelled: break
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
