import NamusKitCore
import SwiftUI

/// Where an auction stands and a bid to place, along the bottom of an auction's screen: the highest bid, how many bids
/// there are, how the person stands, the reserve and the time left; then the app's suggested bids, the most the person
/// will pay, and a button that places it once they confirm.
///
/// ```swift
/// @State private var bid: Price?
///
/// .safeAreaInset(edge: .bottom) {
///     BidPanel(
///         auction.state,
///         bid: $bid,
///         suggestedBids: auction.suggestedBids,
///         words: BidPanel.Words(
///             currentBid: Text("Current bid"),
///             bids: { Text("bids \($0)") },
///             standing: { standing in
///                 switch standing {
///                 case .leading: "You're the highest bidder"
///                 case .outbid: "You've been outbid"
///                 case .won: "You won"
///                 case .lost: "Someone else won"
///                 }
///             },
///             reserve: { $0 == .met ? "Reserve met" : "Reserve not met" },
///             ended: Text("Auction ended"),
///             maximumBid: Text("Your maximum bid"),
///             placeBid: Text("Place bid")
///         )
///     ) { bid in
///         // nil once the bid is placed, or why the app refused it, such as a bid under the next step.
///         try await auction.place(bid)
///     }
/// }
/// ```
///
/// The kit runs no auction: the increments, the least next bid, proxy bids and closing-time extensions are the app's,
/// and so is every word, but Cancel. The panel shows the app's ``AuctionState`` as it is: the highest bid
/// under the app's words for it, the count of bids with the app's noun, how the person stands as a ``Badge`` with the
/// app's words, in the success tone while they lead or won and the warning tone once they don't, the reserve in the
/// app's words, and a ``Countdown`` to the end, or the app's words for the end once it has passed or the app's server
/// has closed or decided it.
///
/// While it's open, the app's suggested bids are chips, and choosing one makes it the bid; the field under them takes
/// the most the person will pay, typed in the auction's money, with the least next bid as its prompt. Place bid stays
/// disabled until there's a bid of at least the least next bid, and asks first, with the amount as the question, the
/// app's words under it where it gives some, the app's words to place, and Cancel; the question goes if the auction
/// ends while it shows. While the app's `placeBid` runs, the button shows a spinner and waits, and VoiceOver announces
/// "In progress"; it runs to its end even where the panel goes first, and the panel tells how it went only while it's
/// there. Each bid placed plays the theme's success haptic. Each bid the app refuses plays its warning haptic,
/// and its reason shows under the field, where VoiceOver says it; a `placeBid` that throws does the same with
/// "Couldn't do that. Try again.". The reason stays until the person changes their bid or places it again. Once it has
/// ended, the chips, the field and the button go, and the standing stays on the same bar. At the accessibility text
/// sizes the button goes under the rest.
///
/// - States: no bids, leading, outbid, reserve met or not, ending soon, ended, won or lost, placing, refused, failed.
/// - Interactions: choose a suggested bid or type one, place it, confirm or cancel.
///
/// VoiceOver reads its parts one by one, before the button: the highest bid, the count, the standing, the reserve and
/// the time left, then the chips as toggles in a group named by the field's label, then the field by that label. As
/// the standing or the reserve changes, VoiceOver says the app's words for it; as the time runs low and runs out, the
/// countdown says so once each, never each minute. Everything wraps, and starts at the leading edge, so it mirrors in
/// right-to-left languages.
///
/// It writes to the log under "ui.bid-panel": at info a suggested bid chosen, by its place, Place bid tapped, the bid
/// confirmed, the confirmation cancelled, and the bid placed; at debug the standing and the reserve as they appear and
/// as they change; at warning a bid the app refused, with the kind of problem; at error a `placeBid` that threw, with
/// the error's summary. Each placing writes one of placed, refused and failed. Never an amount, a bid or any of the
/// app's words. Its parts write their own: the action bar its taps and spinner, the chips their choices, the countdown
/// its phases.
///
/// Don't use it for a fixed price: that's an ``ActionBar`` with a ``PriceLabel``.
///
/// - Made of: an ``ActionBar`` whose summary holds a ``PriceText``, a ``CountText``, a ``Badge``, the reserve in a text
///   role, a ``Countdown``, a ``ChipGroup`` of the suggested bids and a text field on the `fieldSurface(isFocused:
///   isInvalid:)`, with a form field's label and error, and a confirmation dialog.
/// - Used by: an app's auction screens.
public struct BidPanel: View {
    private let state: AuctionState
    private let bid: Binding<Price?>
    private let suggestedBids: [Price]
    private let words: Words
    private let placeBid: @MainActor (Price) async throws -> ValidationMessage?

    /// Creates a bid panel.
    ///
    /// - Parameters:
    ///   - state: Where the auction stands, as the app's server says.
    ///   - bid: The most the person will pay, which choosing a suggested bid or typing sets; nil while there's none.
    ///   - suggestedBids: Bids the app suggests, in order, such as the next few steps; none by default.
    ///   - words: The app's words for what the panel shows.
    ///   - placeBid: Places the bid once the person confirms it, and returns nil where it was placed, or why the app
    ///     refused it, in its words, with the kind of problem, such as a bid under the next step; throws where it
    ///     couldn't ask, as when the network fails. The app sets `state` as the auction moves on.
    public init(
        _ state: AuctionState,
        bid: Binding<Price?>,
        suggestedBids: [Price] = [],
        words: Words,
        placeBid: @escaping @MainActor (Price) async throws -> ValidationMessage?
    ) {
        self.state = state
        self.bid = bid
        self.suggestedBids = suggestedBids
        self.words = words
        self.placeBid = placeBid
    }

    /// The panel, drawn again as the auction's end passes.
    public var body: some View {
        TimelineView(MomentSchedule([state.endDate])) { context in
            BidPanelFace(
                state: state,
                now: context.date,
                bid: bid,
                suggestedBids: suggestedBids,
                words: words,
                placeBid: placeBid
            )
        }
    }
}

/// A bid panel at one moment: open with its chooser and button, or ended. ``BidPanel`` draws it at each moment its
/// schedule gives; the tests draw it at a fixed one.
struct BidPanelFace: View {
    let state: AuctionState
    let now: Date
    let bid: Binding<Price?>
    let suggestedBids: [Price]
    let words: BidPanel.Words
    let placeBid: @MainActor (Price) async throws -> ValidationMessage?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFieldFocused: Bool
    /// The bid the confirmation asks about; nil while it doesn't show.
    @State private var confirming: Price?
    /// The app's `placeBid` placing the bid confirmed, or ended and not yet told; nil while none is.
    @State private var placing: Task<BidPanelLook.Placement, Never>?
    /// What the last placing left under the field, the app's refusal or the kit's words for a failure, until the bid
    /// changes or is placed again.
    @State private var problem: ValidationMessage?
    /// The bids placed, each marked with the theme's success haptic.
    @State private var placements = 0
    /// The refusals and failures, each marked with the theme's warning haptic.
    @State private var problems = 0

    /// A bid panel's face at `now`, showing `problem` under its field as it first appears, as after a refused bid; the
    /// problem is the face's own from then on, set by each placing.
    init(
        state: AuctionState,
        now: Date,
        bid: Binding<Price?>,
        suggestedBids: [Price],
        words: BidPanel.Words,
        problem: ValidationMessage? = nil,
        placeBid: @escaping @MainActor (Price) async throws -> ValidationMessage?
    ) {
        self.state = state
        self.now = now
        self.bid = bid
        self.suggestedBids = suggestedBids
        self.words = words
        self.placeBid = placeBid
        _problem = State(initialValue: problem)
    }

    var body: some View {
        let events = BidPanelEvents(log: log)
        panel(events: events)
            .confirmationDialog(
                confirming.map(BidPanelLook.amountText) ?? Text(verbatim: ""),
                isPresented: BidPanelLook.isPresented($confirming, isOpen: !state.hasEnded(at: now)),
                titleVisibility: .visible,
                presenting: confirming
            ) { chosen in
                Button {
                    guard let confirmed = BidPanelLook.confirm(
                        chosen,
                        state: state,
                        at: now,
                        isPlacing: placing != nil,
                        events: events
                    ) else { return }
                    problem = nil
                    placing = AwaitedWork.start { [placeBid] in
                        await BidPanelLook.place(confirmed, events: events, placeBid: placeBid)
                    }
                } label: {
                    words.placeBid
                }
                Button(role: .cancel) {
                    events.cancelled()
                } label: {
                    Text(KitWords.cancel)
                }
            } message: { _ in
                if let confirmation = words.confirmation {
                    confirmation
                }
            }
            .onOutcome(of: $placing) { placement in
                problem = placement.problem
                switch placement {
                case .placed: placements += 1
                case .refused, .failed: problems += 1
                case .cancelled: break
                }
            }
            .haptic(.success, trigger: placements)
            .haptic(.warning, trigger: problems)
            .onAppear {
                events.appeared(standing: state.standing, reserve: state.reserve)
            }
            .onChange(of: state.standing) { _, standing in
                BidPanelLook.standingChanged(
                    standing,
                    words: words,
                    locale: locale,
                    announcer: announcer,
                    events: events
                )
            }
            .onChange(of: state.reserve) { _, reserve in
                guard let reserve else { return }
                BidPanelLook.reserveChanged(reserve, words: words, locale: locale, announcer: announcer, events: events)
            }
            .onChange(of: bid.wrappedValue) {
                problem = nil
            }
    }

    /// The action bar: with Place bid while the auction is open; once it has ended, the summary alone in the bar.
    private func panel(events: BidPanelEvents) -> some View {
        let isOpen = !state.hasEnded(at: now)
        let canPlace = BidPanelLook.canPlace(bid.wrappedValue, state: state, at: now, isPlacing: placing != nil)
        let place = BarAction(words.placeBid, isEnabled: canPlace) {
            events.placeTapped()
            confirming = bid.wrappedValue
        }
        return ActionBar(
            isLoading: isOpen && placing != nil,
            primary: isOpen ? place : nil,
            secondary: nil,
            summaryAccessibility: BidPanelLook.summaryAccessibility
        ) {
            summary(isOpen: isOpen, events: events)
        }
    }

    /// Where the auction stands, then, while it's open, the suggested bids and the field.
    private func summary(isOpen: Bool, events: BidPanelEvents) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            standing
            if isOpen {
                chooser(events: events)
            }
        }
    }

    /// The highest bid, the count, how the person stands, the reserve, and the time left or the app's words for the
    /// end.
    private var standing: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            if let current = state.currentBid {
                words.currentBid
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                PriceText(current, emphasis: .prominent)
            }
            FlowStack(spacing: \.xSmall) {
                CountText(state.bidCount, noun: { words.bids($0) })
                    .textRole(.secondary)
                if let standing = state.standing {
                    Badge(Text(words.standing(standing)), tone: BidPanelLook.tone(of: standing))
                }
                if let reserve = state.reserve {
                    Text(words.reserve(reserve))
                        .textRole(.secondary)
                }
            }
            if BidPanelLook.countsDown(state) {
                Countdown(until: state.endDate, endedText: words.ended)
            } else {
                words.ended
                    .textRole(.secondary)
            }
        }
        .textMarkRoom()
    }

    /// The suggested bids as chips, then the field for the most the person will pay, with a refusal or a failure
    /// under it.
    private func chooser(events: BidPanelEvents) -> some View {
        VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            if !suggestedBids.isEmpty {
                ChipGroup(
                    title: words.maximumBid,
                    options: BidPanelLook.options(suggestedBids),
                    selection: .single(BidPanelLook.suggestionSelection(suggestedBids, bid: bid, events: events)),
                    layout: .scrolling,
                    accessory: EmptyView(),
                    showsTitle: false
                )
            }
            if let currencyCode = BidPanelLook.currencyCode(
                bid: bid.wrappedValue,
                state: state,
                suggestions: suggestedBids
            ) {
                LabelledInput(label: words.maximumBid, isRequired: false, error: problem, naming: .byInput) {
                    TextField(
                        value: BidPanelLook.amount(of: bid, currencyCode: currencyCode),
                        format: .currency(code: currencyCode),
                        prompt: state.minimumNextBid.map(BidPanelLook.amountText)
                    ) {
                        words.maximumBid
                    }
                    .amountKeyboard()
                    .focused($isFieldFocused)
                    .fieldSurface(isFocused: isFieldFocused, isInvalid: problem != nil)
                }
            }
        }
        .viewAccessibility(BidPanelLook.chooserAccessibility)
    }
}

private extension View {
    /// The keyboard for an amount of money on iOS, with a decimal point; the Mac has one keyboard.
    func amountKeyboard() -> some View {
        #if os(iOS)
        keyboardType(.decimalPad)
        #else
        self
        #endif
    }
}

#Preview {
    @Previewable @State var bid: Price?
    let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
    BidPanel(
        AuctionState(
            currentBid: rupees(12_000),
            bidCount: 14,
            endDate: .now.addingTimeInterval(2_000),
            reserve: .notMet,
            standing: .outbid,
            minimumNextBid: rupees(12_500)
        ),
        bid: $bid,
        suggestedBids: [rupees(12_500), rupees(13_000), rupees(14_000)],
        words: BidPanel.Words(
            currentBid: Text(verbatim: "Current bid"),
            bids: { Text(verbatim: $0 == 1 ? "bid" : "bids") },
            // Built from a string, not a literal resource, so string extraction leaves the preview's words out of the
            // kit's catalog.
            standing: { _ in LocalizedStringResource(stringLiteral: String("You've been outbid")) },
            reserve: { _ in LocalizedStringResource(stringLiteral: String("Reserve not met")) },
            ended: Text(verbatim: "Auction ended"),
            maximumBid: Text(verbatim: "Your maximum bid"),
            placeBid: Text(verbatim: "Place bid")
        )
    ) { _ in nil }
    .theme(.glass)
}
