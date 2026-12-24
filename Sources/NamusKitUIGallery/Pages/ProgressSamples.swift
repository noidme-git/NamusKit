import NamusKitUI
import SwiftUI

/// The samples of the components that show where something is: pages, deadlines, steps and histories, the bar for
/// something still going on, such as a call, a deal's card while it runs and before it opens, priced by a range or per
/// period too, and an auction's bid panel while it runs and once it's won, and its bids.
enum ProgressSample: String, CaseIterable {
    case pageIndicator
    case pageIndicatorWindowed
    case pageIndicatorSegments
    case countdown
    case countdownEndingSoon
    case countdownEnded
    case stepProgress
    case stepProgressFailed
    case statusTimeline
    case statusTimelineExpandable
    case statusTimelineCollapsed
    case shipmentTimeline
    case shipmentTimelineDelivered
    case ongoingBar
    case ongoingBarStop
    case dealCard
    case dealCardUpcoming
    case dealCardPriceRange
    case dealCardPricePerPeriod
    case bidPanel
    case bidPanelWon
    case bidHistory
}

/// One of the progress samples, drawn with the theme above it.
struct ProgressSampleView: View {
    let sample: ProgressSample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let width: CGFloat = 320
    private static let day: TimeInterval = 24 * 60 * 60
    /// Monday, 30 November 2026, 00:53 UTC: a fixed moment, so the dated samples draw the same each time.
    private static let moment = Date(timeIntervalSince1970: 1_796_000_000)

    @State private var loader = SampleImageLoader()

    var body: some View {
        switch sample {
        case .pageIndicator:
            PageIndicator(count: 5, selection: .constant(1))
        case .pageIndicatorWindowed:
            PageIndicator(count: 12, selection: .constant(6))
        case .pageIndicatorSegments:
            PageIndicator(count: 4, selection: .constant(1), style: .segments(progress: 0.4))
                .frame(width: Self.width)
        case .countdown:
            DeadlineSample(secondsLeft: 3 * 60 * 60)
        case .countdownEndingSoon:
            DeadlineSample(secondsLeft: 30 * 60)
        case .countdownEnded:
            DeadlineSample(secondsLeft: -60)
        case .stepProgress:
            StepProgress(Self.checkout(failing: false)) { _ in }
                .frame(width: Self.width)
        case .stepProgressFailed:
            StepProgress(Self.checkout(failing: true))
                .frame(width: Self.width)
        case .statusTimeline:
            StatusTimeline(Self.order, expandsDetails: false)
                .frame(width: Self.width)
        case .statusTimelineExpandable:
            StatusTimeline(Self.order)
                .frame(width: Self.width)
        case .statusTimelineCollapsed:
            StatusTimeline(Self.returnHistory, expandsDetails: false, collapsedCount: 2)
                .frame(width: Self.width)
        case .shipmentTimeline:
            ShipmentTimeline(
                Self.shipment(delivered: false),
                arrival: Text(verbatim: "Arriving tomorrow"),
                items: Self.parcel
            ) {}
            .frame(width: Self.width)
            .imageLoader(loader)
        case .shipmentTimelineDelivered:
            ShipmentTimeline(Self.shipment(delivered: true), arrival: Text(verbatim: "Delivered on 2 December")) {}
                .frame(width: Self.width)
        case .ongoingBar:
            // A call on hold for the moment, four minutes and twelve seconds in: the same time each drawing.
            OngoingBar(
                String("Return to call"),
                systemImage: "phone.fill",
                since: Self.moment.addingTimeInterval(-252),
                pausedAt: Self.moment
            ) {}
            .frame(width: Self.width)
        case .ongoingBarStop:
            OngoingBar(
                String("Sharing your location"),
                systemImage: "location.fill",
                tone: .accent,
                stop: BarAction(String("Stop sharing"), systemImage: "stop.fill", role: .destructive) {}
            ) {}
            .frame(width: Self.width)
        case .dealCard:
            DealSample(opensIn: nil)
                .frame(width: Self.cardWidth)
                .imageLoader(loader)
        case .dealCardUpcoming:
            DealSample(opensIn: 2 * 60 * 60)
                .frame(width: Self.cardWidth)
                .imageLoader(loader)
        case .dealCardPriceRange, .dealCardPricePerPeriod:
            DealSample(opensIn: nil, product: sample.pricedProduct)
                .frame(width: Self.cardWidth)
                .imageLoader(loader)
        case .bidPanel:
            BidSample(standing: .outbid)
                .frame(width: Self.width)
        case .bidPanelWon:
            BidSample(standing: .won)
                .frame(width: Self.width)
        case .bidHistory:
            BidHistoryList(Self.bids, empty: Text(verbatim: "No bids yet"))
                .frame(width: Self.width)
        }
    }

    private static let cardWidth: CGFloat = 180

    /// A kettle on a deal, half its price, with three left.
    static let kettle = ProductSummary(
        id: "sample-kettle",
        title: Text(verbatim: "Steel kettle, 1.5 L"),
        image: ImageReference(id: "sample-photo", accessibilityLabel: Text(verbatim: "Steel kettle")),
        price: Pricing(amount: 899, currencyCode: "INR"),
        originalPrice: Price(amount: 1_799, currencyCode: "INR"),
        stock: .limited(remaining: 3),
        isSponsored: false
    )

    /// An auction's words in English, as an app gives them from its String Catalog; built from strings, not literal
    /// resources, so they never reach the kit's.
    static var auctionWords: BidPanel.Words {
        BidPanel.Words(
            currentBid: Text(verbatim: "Current bid"),
            bids: { Text(verbatim: $0 == 1 ? "bid" : "bids") },
            standing: { standing in
                let words = switch standing {
                case .leading: "You're the highest bidder"
                case .outbid: "You've been outbid"
                case .won: "You won"
                case .lost: "Someone else won"
                }
                return LocalizedStringResource(stringLiteral: words)
            },
            reserve: { reserve in
                LocalizedStringResource(stringLiteral: reserve == .met ? "Reserve met" : "Reserve not met")
            },
            ended: Text(verbatim: "Auction ended"),
            maximumBid: Text(verbatim: "Your maximum bid"),
            placeBid: Text(verbatim: "Place bid"),
            confirmation: Text(verbatim: "A bid can't be taken back.")
        )
    }

    /// A checkout's steps: at the address, or with its payment failed.
    static func checkout(failing: Bool) -> [ProgressStep] {
        [
            ProgressStep(id: "cart", title: Text(verbatim: "Cart"), status: .complete),
            ProgressStep(id: "address", title: Text(verbatim: "Address"), status: failing ? .complete : .current),
            ProgressStep(id: "payment", title: Text(verbatim: "Payment"), status: failing ? .failed : .upcoming),
            ProgressStep(id: "review", title: Text(verbatim: "Review"), status: .upcoming)
        ]
    }

    /// A parcel's stages: out for delivery after an attempt the carrier reported, or delivered the day after it.
    static func shipment(delivered: Bool) -> [ShipmentStage] {
        [
            ShipmentStage(ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: moment, status: .complete)),
            ShipmentStage(
                ProgressStep(
                    id: "out",
                    title: Text(verbatim: "Out for delivery"),
                    date: moment.addingTimeInterval(day),
                    status: delivered ? .complete : .current
                ),
                exception: Text(verbatim: "Delivery attempted. We'll try again tomorrow.")
            ),
            ShipmentStage(
                ProgressStep(
                    id: "delivered",
                    title: Text(verbatim: "Delivered"),
                    date: delivered ? moment.addingTimeInterval(2 * day) : nil,
                    status: delivered ? .complete : .upcoming
                )
            )
        ]
    }

    /// The photos of the products in a parcel.
    static let parcel = [
        ImageReference(id: "parcel-kettle", accessibilityLabel: Text(verbatim: "Kettle")),
        ImageReference(id: "parcel-mugs", accessibilityLabel: Text(verbatim: "Two mugs"))
    ]

    /// A return's history, its refund started and not yet in the account: the newest two show under Show all.
    static var returnHistory: [ProgressStep] {
        let reached = ["Return requested", "Return approved", "Picked up", "Received", "Refund started"]
        let steps = reached.enumerated().map { index, title in
            ProgressStep(
                id: "return-\(index)",
                title: Text(verbatim: title),
                date: moment.addingTimeInterval(Double(index) * day),
                status: index == reached.count - 1 ? .current : .complete
            )
        }
        return steps + [ProgressStep(id: "return-refunded", title: Text(verbatim: "Refunded"), status: .upcoming)]
    }

    /// An order's history, shipped and not yet delivered.
    static var order: [ProgressStep] {
        [
            ProgressStep(id: "placed", title: Text(verbatim: "Placed"), date: moment, status: .complete),
            ProgressStep(
                id: "shipped",
                title: Text(verbatim: "Shipped"),
                detail: Text(verbatim: "Left the warehouse in Pune"),
                date: moment.addingTimeInterval(day),
                status: .current
            ),
            ProgressStep(id: "delivered", title: Text(verbatim: "Delivered"), status: .upcoming)
        ]
    }
}

/// A deal on the kettle, or on `product`, fixed when it first appears so it counts down rather than starting again at
/// each update: live for three hours with most of it claimed, or opening after `opensIn` seconds.
private struct DealSample: View {
    let opensIn: TimeInterval?
    var product: ProductSummary?

    @State private var start = Date.now

    var body: some View {
        let opens = opensIn.map { start.addingTimeInterval($0) }
        DealCard(
            product ?? ProgressSampleView.kettle,
            opening: opens.map { DealCard.Opening($0, label: Text(verbatim: "Starts in")) },
            ends: (opens ?? start).addingTimeInterval(3 * 60 * 60),
            endedText: Text(verbatim: "Deal ended"),
            claimed: DealCard.Claim(0.8, label: Text(verbatim: "Claimed"))
        ) {}
    }
}

/// An auction four hours from its end, fixed when it first appears, with a reserve met and suggested bids, the person
/// `standing`; its bid held as an app's state holds it.
private struct BidSample: View {
    let standing: AuctionState.Standing

    @State private var start = Date.now
    @State private var bid: Price?

    var body: some View {
        let rupees = { (amount: Decimal) in Price(amount: amount, currencyCode: "INR") }
        BidPanel(
            AuctionState(
                currentBid: rupees(2_400),
                bidCount: 14,
                endDate: start.addingTimeInterval(4 * 60 * 60),
                reserve: .met,
                standing: standing,
                minimumNextBid: rupees(2_500)
            ),
            bid: $bid,
            suggestedBids: [rupees(2_500), rupees(2_600), rupees(3_000)],
            words: ProgressSampleView.auctionWords
        ) { _ in nil }
    }
}

/// A deadline fixed when it first appears, so it counts down rather than starting again at each update.
private struct DeadlineSample: View {
    let secondsLeft: TimeInterval

    @State private var start = Date.now

    var body: some View {
        Countdown(until: start.addingTimeInterval(secondsLeft), endedText: Text(verbatim: "Deal ended"))
    }
}

extension ProgressSample {
    /// The product this sample's deal card prices in place of the kettle: the display samples' shirt sold in sizes from
    /// 899 to 1,299 Indian rupees, or their bike hired at 899 a week; nil for the other samples.
    var pricedProduct: ProductSummary? {
        switch self {
        case .dealCardPriceRange: DisplaySample.productCardPriceRange.pricedProduct
        case .dealCardPricePerPeriod: DisplaySample.productCardPricePerPeriod.pricedProduct
        default: nil
        }
    }
}
