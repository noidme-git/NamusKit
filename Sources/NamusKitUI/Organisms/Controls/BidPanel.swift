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
///         refusal: auction.refusal,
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
/// app's words under it where it gives some, the app's words to place, and Cancel. While the app's `placeBid` runs, the
/// button shows a spinner and waits, and VoiceOver announces "In progress"; a bid placed plays the theme's success
/// haptic. Where the app refuses a bid, its reason shows under the field; where `placeBid` throws, "Couldn't do that.
/// Try again." does, each with the theme's warning haptic. Once it has ended, the chips, the field and the button go,
/// and the standing stays. At the accessibility text sizes the button goes under the rest.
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
/// as they change; at warning a refusal, with the app's reason; at error a `placeBid` that threw, with the error's
/// summary. Never an amount, a bid or any of the app's words. Its parts write their own: the action bar its taps and
/// spinner, the chips their choices, the countdown its phases.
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
    private let refusal: ValidationMessage?
    private let words: Words
    private let placeBid: @MainActor (Price) async throws -> Void

    /// Creates a bid panel.
    ///
    /// - Parameters:
    ///   - state: Where the auction stands, as the app's server says.
    ///   - bid: The most the person will pay, which choosing a suggested bid or typing sets; nil while there's none.
    ///   - suggestedBids: Bids the app suggests, in order, such as the next few steps; none by default.
    ///   - refusal: Why the app refused the last bid, in its words, with the kind of problem; nil, the default, while
    ///     none was refused. The app sets it, and clears it as the person changes their bid.
    ///   - words: The app's words for what the panel shows.
    ///   - placeBid: Places the bid once the person confirms it; throws where it couldn't, as when the network fails.
    ///     The app sets `state` and `refusal` before it returns: the panel shows the outcome from them.
    public init(
        _ state: AuctionState,
        bid: Binding<Price?>,
        suggestedBids: [Price] = [],
        refusal: ValidationMessage? = nil,
        words: Words,
        placeBid: @escaping @MainActor (Price) async throws -> Void
    ) {
        self.state = state
        self.bid = bid
        self.suggestedBids = suggestedBids
        self.refusal = refusal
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
                refusal: refusal,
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
    let refusal: ValidationMessage?
    let words: BidPanel.Words
    let placeBid: @MainActor (Price) async throws -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFieldFocused: Bool
    /// The bid the confirmation asks about; nil while it doesn't show.
    @State private var confirming: Price?
    /// The bid the app's `placeBid` is placing; nil while none is.
    @State private var placing: Price?
    /// Whether the last `placeBid` threw, until the bid changes.
    @State private var didFail = false
    /// The bids placed, each marked with the theme's success haptic.
    @State private var placements = 0
    /// The refusals and failures, each marked with the theme's warning haptic.
    @State private var problems = 0

    var body: some View {
        let events = BidPanelEvents(log: log)
        panel(events: events)
            .confirmationDialog(
                confirming.map(BidPanelLook.amountText) ?? Text(verbatim: ""),
                isPresented: BidPanelLook.isPresented($confirming),
                titleVisibility: .visible,
                presenting: confirming
            ) { chosen in
                Button {
                    events.confirmed()
                    placing = chosen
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
            .task(id: placing) {
                guard let placing else { return }
                let failed = await BidPanelLook.place(placing, events: events, placeBid: placeBid)
                didFail = failed
                if failed {
                    problems += 1
                } else {
                    placements += 1
                }
                self.placing = nil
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
            .onChange(of: refusal?.reason) { _, reason in
                guard let reason else { return }
                events.refused(reason)
                problems += 1
            }
            .onChange(of: bid.wrappedValue) {
                didFail = false
            }
    }

    /// The action bar with Place bid while the auction is open; once it has ended, the summary alone on the bar's
    /// surface.
    @ViewBuilder
    private func panel(events: BidPanelEvents) -> some View {
        if state.hasEnded(at: now) {
            let metrics = ActionBarMetrics(theme.components.actionBar, in: theme)
            summary(isOpen: false, events: events)
                .frame(maxWidth: .infinity, alignment: .leading)
                .viewAccessibility(BidPanelLook.summaryAccessibility)
                .padding(.vertical, metrics.padding.vertical)
                .padding(.horizontal, metrics.padding.horizontal)
                .frame(maxWidth: .infinity)
                .surface(.bar, extendingInto: .bottom)
        } else {
            let canPlace = BidPanelLook.canPlace(bid.wrappedValue, state: state, at: now, isPlacing: placing != nil)
            ActionBar(
                isLoading: placing != nil,
                primary: BarAction(words.placeBid, isEnabled: canPlace) {
                    events.placeTapped()
                    confirming = bid.wrappedValue
                },
                secondary: nil,
                summaryAccessibility: BidPanelLook.summaryAccessibility
            ) {
                summary(isOpen: true, events: events)
            }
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
                CountText(state.bidCount, noun: words.bids)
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
                let message = refusal ?? (didFail ? ValidationMessage(KitWords.couldNotDoThat) : nil)
                LabelledInput(label: words.maximumBid, isRequired: false, error: message, naming: .byInput) {
                    TextField(
                        value: BidPanelLook.amount(of: bid, currencyCode: currencyCode),
                        format: .currency(code: currencyCode),
                        prompt: state.minimumNextBid.map(BidPanelLook.amountText)
                    ) {
                        words.maximumBid
                    }
                    .amountKeyboard()
                    .focused($isFieldFocused)
                    .fieldSurface(isFocused: isFieldFocused, isInvalid: message != nil)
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
    ) { _ in }
    .theme(.glass)
}
