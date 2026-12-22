import SwiftUI

/// The states a return is shown in: choosing the items and why, an item that can't be returned among them; choosing a
/// pickup slot; reviewing a return of damaged items, which costs nothing; reviewing one for a change of mind, its
/// pickup fee a line of the refund; and the return requested.
enum ReturnsState: PageState {
    case items
    case pickup
    case review
    case feeCharged
    case requested

    static let gallery = ReturnsState.items
}

/// A return on its way to being requested: the delivered order's lines, the ones chosen to go back and why, the
/// pickup slot, and what comes back: the items' price, less a pickup fee for a change of mind, each a line of its own.
/// A value the page keeps; every change a person makes goes through it.
struct ReturnRequest: Equatable {
    /// The steps' identifiers, in order.
    static let stepIDs = ["items", "pickup", "review"]
    /// What collecting the items costs, in rupees, where a person changed their mind; nothing for other reasons.
    static let pickupFee: Decimal = 49
    /// The reasons a person can give, in the menu's order: the last is a change of mind, which costs the pickup fee.
    static let reasons = [
        FormField.Option(id: "doesNotFit", title: Text(verbatim: "Doesn't fit")),
        FormField.Option(id: "notAsDescribed", title: Text(verbatim: "Not as described")),
        FormField.Option(id: "damaged", title: Text(verbatim: "Arrived damaged")),
        FormField.Option(id: "changedMind", title: Text(verbatim: "Changed my mind"))
    ]
    /// The lines sold as final sale, which can't be returned.
    static let finalSale: Set<String> = ["p08"]
    /// The slots a courier can collect the items in: Tuesday 1 December 2026's morning, its afternoon, with two left,
    /// and its evening, full, then Wednesday's morning, each three hours from 09:00 in India. A slot shows no fee of
    /// its own: what the pickup costs depends on the reason, and shows in the refund.
    static let slots: [TimeSlot] = {
        let tuesday = Date(timeIntervalSince1970: 1_796_095_800)
        let hour: TimeInterval = 3_600
        func slot(_ id: String, from start: TimeInterval, _ availability: TimeSlot.Availability) -> TimeSlot {
            let begins = tuesday.addingTimeInterval(start * hour)
            let interval = DateInterval(start: begins, duration: 3 * hour)
            return TimeSlot(id: id, interval: interval, availability: availability)
        }
        return [
            slot("tue-morning", from: 0, .available),
            slot("tue-afternoon", from: 3, .limited(Text(verbatim: "2 left"))),
            slot("tue-evening", from: 6, .full),
            slot("wed-morning", from: 24, .available)
        ]
    }()

    /// The step the return is at, from 0.
    var step: Int
    /// The identifiers of the lines chosen to go back.
    var chosen: Set<String> = []
    /// The identifier of the reason given; nil until one is.
    var reasonID: String?
    /// The identifier of the pickup slot chosen; nil until one is.
    var slotID: TimeSlot.ID?
    /// Whether the return has been requested.
    private(set) var isRequested = false
    /// The delivered order's lines: the cart's three, as they were bought.
    let lines = CartContents(.lines).items

    /// The return as `state` shows it.
    init(_ state: ReturnsState) {
        step = 0
        switch state {
        case .items:
            break
        case .pickup:
            step = 1
            chosen = ["p03", "p07"]
            reasonID = "doesNotFit"
        case .review, .requested:
            step = 2
            chosen = ["p03", "p07"]
            reasonID = "damaged"
            slotID = "tue-morning"
            isRequested = state == .requested
        case .feeCharged:
            step = 2
            chosen = ["p03"]
            reasonID = "changedMind"
            slotID = "wed-morning"
        }
    }

    /// Why `item` can't be returned; nil where it can.
    func reason(for item: CartContents.Item) -> Text? {
        Self.finalSale.contains(item.id) ? Text(verbatim: "Sold as final sale, so it can't be returned") : nil
    }

    /// The lines going back: those chosen that can be returned, in the order's order.
    var returning: [CartContents.Item] {
        lines.filter { chosen.contains($0.id) && reason(for: $0) == nil }
    }

    /// The pickup slot chosen, where it can be booked.
    var slot: TimeSlot? {
        Self.slots.first { $0.id == slotID && $0.availability != .full }
    }

    /// The reason given.
    var reason: FormField.Option? {
        Self.reasons.first { $0.id == reasonID }
    }

    /// What the pickup costs, in rupees: the fee for a change of mind, while something goes back; else nothing, so
    /// the refund is never less than nothing.
    var fee: Decimal {
        reasonID == "changedMind" && !returning.isEmpty ? Self.pickupFee : 0
    }

    /// What comes back, in rupees: the price paid for the lines going back, less the pickup's fee.
    var refund: Decimal {
        returning.reduce(0) { $0 + $1.total } - fee
    }

    /// The refund's lines, shown from the first step: the items going back, then the pickup's fee, where it applies.
    /// Their amounts add up to ``refund``.
    var summary: [SummaryLine] {
        let items = returning.reduce(Decimal(0)) { $0 + $1.total }
        var lines = [SummaryLine(id: "items", label: "Items (\(returning.count))", amount: items)]
        if fee > 0 {
            lines.append(SummaryLine(id: "pickupFee", label: "Pickup fee", amount: -fee))
        }
        return lines
    }

    /// The steps as the progress shows them: done, current or to come.
    var steps: [ProgressStep] {
        let titles = ["Items", "Pickup", "Review"]
        return Self.stepIDs.indices.map { index in
            ProgressStep(
                id: Self.stepIDs[index],
                title: Text(verbatim: titles[index]),
                status: index < step ? .complete : index == step ? .current : .upcoming
            )
        }
    }

    /// Whether the step lets people go on: an item that can be returned and a reason, then a slot that isn't full; on
    /// the last step, whether every choice is made.
    var canContinue: Bool {
        switch step {
        case 0: hasItems
        case 1: slot != nil
        default: hasItems && slot != nil
        }
    }

    private var hasItems: Bool {
        !returning.isEmpty && reasonID != nil
    }

    /// Goes back to the step with the identifier `id`, where it's one already done; a step to come stays out of reach.
    mutating func goBack(to id: String) {
        guard let index = Self.stepIDs.firstIndex(of: id), index < step else { return }
        step = index
    }

    /// Whether the return can be requested now: from the last step, with every choice made, and only once.
    var canRequest: Bool {
        step == Self.stepIDs.count - 1 && canContinue && !isRequested
    }

    /// Requests the return, where it can be requested, and gives when the courier comes: the start of the slot
    /// chosen, for the order the return is from. Nil where nothing was requested, as on a second request.
    @discardableResult
    mutating func request() -> Date? {
        guard canRequest, let slot else { return nil }
        isRequested = true
        return slot.interval.start
    }
}

/// Returning items from a delivered order, in three steps: which items go back and why, when a courier collects them,
/// and a review of the return, under the steps' progress and beside the refund, over a bar to go on and, last, to
/// request the return; then the return requested.
///
/// It fills the step flow template with a ``StepProgress`` whose steps done can be gone back to; a ``ChoiceGroup`` of
/// the order's lines, several to choose, each a ``CartRow`` of the order, one sold as final sale unavailable with its
/// reason, and a ``FormField`` that chooses the reason from a menu, its help saying a change of mind costs the pickup
/// fee before anyone chooses it; a ``SlotPicker`` of the courier's slots, a full one struck through; a review whose
/// parts each have a ``SectionHeader``; a ``PriceBreakdown`` of the refund with the fee as a line of its own from the
/// first step; and an ``ActionBar``. Requesting the return shows the outcome template in the flow's place, so it can't
/// be requested twice, with the refund and the pickup as ``FactRow``s; where the flow was opened from an order's page,
/// Back to Order goes back to it. Nothing is chosen for a person, and the page writes nothing of its own: its parts
/// write their choices.
struct ReturnsPage: View {
    @State private var request: ReturnRequest
    private let onRequested: ((Date) -> Void)?

    /// The return in `state`; `onRequested` tells the order's page the return is requested, with when the courier
    /// comes. The state sets the page up once, as it opens; the shell draws a state it switches to afresh, with
    /// `.id(state)`.
    init(state: ReturnsState, onRequested: ((Date) -> Void)? = nil) {
        _request = State(initialValue: ReturnRequest(state))
        self.onRequested = onRequested
    }

    var body: some View {
        if request.isRequested {
            ReturnOutcome(request: request)
        } else {
            StepFlowTemplate(
                step: $request.step,
                count: ReturnRequest.stepIDs.count,
                canContinue: request.canContinue
            ) {
                switch request.step {
                case 0: ReturnItemsStep(request: $request)
                case 1: ReturnPickupStep(request: $request)
                default: ReturnReviewStep(request: request)
                }
            } progress: {
                StepProgress(request.steps) { id in
                    request.goBack(to: id)
                }
            } summary: {
                PriceBreakdown(lines: request.summary.map(\.fact), total: SampleShop.rupees(request.refund))
            } summaryLabel: {
                PriceText(SampleShop.rupees(request.refund))
            } bar: { flow in
                if flow.isLast {
                    ActionBar(primary: BarAction(String("Request Return"), isEnabled: request.canRequest) {
                        if let pickup = request.request() {
                            onRequested?(pickup)
                        }
                    })
                } else {
                    ActionBar(primary: BarAction(String("Continue")) { flow.next() })
                }
            }
            .navigationTitle(Text(verbatim: "Return Items"))
        }
    }
}

/// The return's first step: the order's lines, several to choose, one sold as final sale unavailable with its reason,
/// and why they're going back, chosen from a menu whose help says what a change of mind costs.
private struct ReturnItemsStep: View {
    @Binding var request: ReturnRequest

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            ChoiceGroup(
                Text(verbatim: "Return which items"),
                options: request.lines,
                selection: $request.chosen
            ) { item in
                CartRow(item.line, quantity: item.quantity)
            } disabledReason: { item in
                request.reason(for: item)
            }
            FormField(
                Text(verbatim: "Why are they going back?"),
                selection: $request.reasonID,
                options: ReturnRequest.reasons,
                placeholder: Text(verbatim: "Choose a reason"),
                help: Text(verbatim: "A change of mind costs \(fee) for the pickup; the other reasons cost nothing."),
                isRequired: true
            )
        }
    }

    private var fee: String {
        SampleShop.money(ReturnRequest.pickupFee, in: locale)
    }
}

/// The return's second step: the courier's slots to collect the items in, a full one struck through.
private struct ReturnPickupStep: View {
    @Binding var request: ReturnRequest

    var body: some View {
        SlotPicker(String("Pickup slot"), slots: ReturnRequest.slots, selection: $request.slotID)
    }
}

/// The return's last step: what goes back, when it's collected, and where the refund goes, each a section under a
/// ``SectionHeader`` that VoiceOver's rotor moves between as headings.
private struct ReturnReviewStep: View {
    let request: ReturnRequest

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.large) {
            section("Returning") {
                ForEach(request.returning) { item in
                    CartRow(item.line, quantity: item.quantity)
                }
                if let reason = request.reason {
                    reason.title.textRole(.secondary)
                }
            }
            if let slot = request.slot {
                section("Pickup") {
                    ListRow(Text(verbatim: OrderDates.day(slot.interval.start, in: locale)), subtitle: hours(of: slot))
                }
            }
            section("Refund to") {
                ListRow(Text(verbatim: "UPI"), subtitle: Text(verbatim: "The way the order was paid for"))
            }
        }
    }

    /// The hours `slot` runs, as the reader's locale writes them.
    private func hours(of slot: TimeSlot) -> Text {
        Text(slot.interval.start..<slot.interval.end, format: .interval.hour().minute())
    }

    /// A section of the review: its title as a heading, over what it holds.
    private func section(_ title: String, @ViewBuilder content: () -> some View) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(title)
            content()
        }
    }
}

/// The return requested: that a courier collects the items in the slot chosen, the refund and the pickup as facts, and,
/// where the flow was opened from an order's page, Back to Order, which goes back to it.
private struct ReturnOutcome: View {
    let request: ReturnRequest

    @Environment(\.locale) private var locale
    @Environment(\.isPresented) private var isOpenedFromOrder
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        OutcomeTemplate(
            String("Return requested"),
            status: .success,
            detail: Text(verbatim: """
                A courier collects the items in the slot you chose. The refund goes back the way the order was paid \
                for once they're checked.
                """),
            facts: {
                FactRow(Fact(
                    id: "refund",
                    label: Text(verbatim: "Refund"),
                    value: .shown(SampleShop.amount(request.refund))
                ))
                if let slot = request.slot {
                    FactRow(Fact(
                        id: "pickup",
                        label: Text(verbatim: "Pickup"),
                        value: .shown(Text(verbatim: OrderDates.day(slot.interval.start, in: locale)))
                    ))
                }
            },
            bar: {
                if isOpenedFromOrder {
                    ActionBar(primary: BarAction(String("Back to Order")) { dismiss() })
                }
            }
        )
    }
}

#Preview("Returns") {
    PagePreview(.returns) { (state: ReturnsState) in
        ReturnsPage(state: state)
    }
}
