import NamusKitUI
import SwiftUI

/// An order once it's placed: what was bought, where it goes and how it was paid for, as checkout left it, and how far
/// it has come since: shipped, out for delivery, delivered, or cancelled, or sent back. A value the page keeps; every
/// change a person makes goes through it, at the moment the page is looked at, `now`.
///
/// The sample's order follows one story, timed from when it was placed: it ships the next day, goes out for delivery on
/// the third morning and reaches the door that afternoon, or the next day when no one was in. Each state looks at the
/// order at a moment of that story.
struct PlacedOrder: Equatable {
    /// How far the order has come.
    enum Progress: Equatable {
        /// Placed, and not shipped yet: it can still be cancelled.
        case placed
        /// Handed to the courier.
        case shipped
        /// On the courier's round, to the door today.
        case outForDelivery
        /// Taken to the door but not delivered, to be tried again.
        case deliveryAttempted
        /// Delivered: its items can be returned until the window closes.
        case delivered
        /// Cancelled before it shipped: what was paid is on its way back.
        case cancelled
        /// Delivered, then a return asked for: a courier collects the items, and the refund follows.
        case returnRequested
    }

    /// What the tracking's heading says: when the order arrives, when it arrived, or what happened instead.
    enum Arrival: Equatable {
        /// It's expected on the date.
        case expected(Date)
        /// It was delivered on the date.
        case delivered(Date)
        /// It was cancelled on the date.
        case cancelled(Date)
        /// A courier collects the items being returned on the date.
        case pickup(Date)
    }

    private static let hour: TimeInterval = 3_600
    private static let day: TimeInterval = 24 * hour

    /// How long after delivery items can be returned: seven days.
    static let returnWindow: TimeInterval = 7 * day
    /// How long a refund takes, at most, to reach the way the order was paid for: five days.
    static let refundTime: TimeInterval = 5 * day

    /// What was bought, where it goes and how it was paid for: the order checkout placed.
    let contents: CheckoutOrder
    /// When the order was placed.
    let placedAt: Date
    /// The moment the page is looked at.
    var now: Date
    /// How far the order has come.
    private(set) var progress: Progress
    /// What the page shows: the order, placeholders while it loads, or a failure to try again.
    private(set) var phase: ContentPhase
    /// When the order was cancelled or its return asked for; nil before either.
    private var changedAt: Date?
    /// When a courier collects the items being returned, as the return's steps booked it; nil before a return is
    /// asked for there.
    private var bookedPickup: Date?

    /// The order as `state` shows it, looked at `now`: checkout's three lines, paid for by bank app, at the moment of
    /// the story the state stands for.
    init(_ state: OrderDetailState, now: Date = SampleShop.moment) {
        contents = CheckoutOrder(.review)
        self.now = now
        phase = switch state {
        case .loading: .loading
        case .failed: .failed
        default: .loaded
        }
        let (progress, age) = Self.moment(of: state)
        self.progress = progress
        placedAt = now.addingTimeInterval(-age)
        if progress == .cancelled || progress == .returnRequested {
            changedAt = now.addingTimeInterval(-Self.hour)
        }
    }

    /// The moment of the story `state` stands for: how far the order has come, and how long ago it was placed. Loading
    /// and a failed load stand for the order shipped.
    private static func moment(of state: OrderDetailState) -> (Progress, TimeInterval) {
        switch state {
        case .placed: (.placed, hour)
        case .shipped, .loading, .failed: (.shipped, 30 * hour)
        case .outForDelivery: (.outForDelivery, 70 * hour)
        case .deliveryAttempted: (.deliveryAttempted, 80 * hour)
        case .delivered: (.delivered, 100 * hour)
        case .cancelled: (.cancelled, 3 * hour)
        case .returnRequested: (.returnRequested, 150 * hour)
        }
    }

    /// The order's stages, oldest first, each done, reached now or to come: on its way, ordered, shipped, out for
    /// delivery and delivered, with the problem at the door where a delivery failed; cancelled, its refund; returned,
    /// its pickup and refund.
    var stages: [ShipmentStage] {
        switch progress {
        case .cancelled:
            [
                stage("ordered", "Ordered", at: placedAt, .complete),
                stage("cancelled", "Cancelled", detail: "You cancelled this order before it shipped.", at: changedAt,
                      .complete),
                stage("refund", "Refund on its way", detail: "Back to your \(paidWith) within five days.",
                      at: changedAt?.addingTimeInterval(Self.refundTime), .current)
            ]
        case .returnRequested:
            [
                stage("ordered", "Ordered", at: placedAt, .complete),
                stage("delivered", "Delivered", at: firstAttempt, .complete),
                stage("returnRequested", "Return requested", at: changedAt, .current),
                stage("pickup", "Pickup", detail: "A courier collects the items from your door.", at: pickup,
                      .upcoming),
                stage("refund", "Refund", detail: "Back to your \(paidWith) once the items reach us.", at: nil,
                      .upcoming)
            ]
        default:
            tracking
        }
    }

    /// What the tracking's heading says.
    var arrival: Arrival {
        switch progress {
        case .placed, .shipped, .outForDelivery: .expected(firstAttempt)
        case .deliveryAttempted: .expected(secondAttempt)
        case .delivered: .delivered(firstAttempt)
        case .cancelled: .cancelled(changedAt ?? now)
        case .returnRequested: .pickup(pickup)
        }
    }

    /// Whether the order can still be cancelled: only before it ships.
    var canCancel: Bool {
        progress == .placed
    }

    /// The moment the window for returning the items closes, once they're delivered; nil before delivery and once a
    /// return is asked for.
    var returnDeadline: Date? {
        progress == .delivered ? firstAttempt.addingTimeInterval(Self.returnWindow) : nil
    }

    /// Whether the items can be returned now: delivered, and before the window closes.
    var canReturn: Bool {
        returnDeadline.map { now < $0 } ?? false
    }

    /// The way the order was paid for, as its refund goes back to it: "bank account".
    var paidWith: String {
        contents.method?.refundsTo ?? "original payment method"
    }

    /// What cancelling does with the money, as the question before it says: where it goes back to, and when.
    var cancelNotice: String {
        "What you paid goes back to your \(paidWith) within five days."
    }

    /// Cancels the order, where it can still be: what was paid goes back.
    mutating func cancel() {
        guard canCancel else { return }
        progress = .cancelled
        changedAt = now
    }

    /// Asks to return the items, while the window is open, as the return's own steps requested it: a courier collects
    /// them at `pickup`, the start of the slot chosen, and the refund follows.
    mutating func requestReturn(pickup: Date) {
        guard canReturn else { return }
        progress = .returnRequested
        changedAt = now
        bookedPickup = pickup
    }

    /// Loads the order again after a failure.
    mutating func reload() {
        guard phase == .failed else { return }
        phase = .loaded
    }

    /// The stages of an order on its way: those before the one reached done, the one reached now, those after to
    /// come; a failed delivery's problem at the door.
    private var tracking: [ShipmentStage] {
        let reached = switch progress {
        case .placed: 0
        case .shipped: 1
        case .outForDelivery, .deliveryAttempted: 2
        default: 4
        }
        func status(_ index: Int) -> ProgressStep.Status {
            index < reached ? .complete : index == reached ? .current : .upcoming
        }
        let delivered = progress == .deliveryAttempted ? secondAttempt : firstAttempt
        return [
            stage("ordered", "Ordered", at: placedAt, status(0)),
            stage("shipped", "Shipped", detail: "Handed to the courier.", at: reached >= 1 ? shippedAt : nil,
                  status(1)),
            stage("outForDelivery", "Out for delivery", detail: "On the courier's round today.",
                  at: reached >= 2 ? outForDeliveryAt : nil, status(2),
                  exception: progress == .deliveryAttempted
                      ? "No one was at the door, so the courier will try again tomorrow." : nil),
            stage("delivered", "Delivered", at: delivered, status(3))
        ]
    }

    /// A stage with the identifier `id`, its words, its date and its status.
    private func stage(
        _ id: String,
        _ title: String,
        detail: String? = nil,
        at date: Date?,
        _ status: ProgressStep.Status,
        exception: String? = nil
    ) -> ShipmentStage {
        ShipmentStage(
            ProgressStep(
                id: id,
                title: Text(verbatim: title),
                detail: detail.map { Text(verbatim: $0) },
                date: date,
                status: status
            ),
            exception: exception.map { Text(verbatim: $0) }
        )
    }

    /// When the order was handed to the courier: the day after it was placed.
    private var shippedAt: Date {
        placedAt.addingTimeInterval(20 * Self.hour)
    }

    /// When it went out for delivery: the third morning.
    private var outForDeliveryAt: Date {
        placedAt.addingTimeInterval(68 * Self.hour)
    }

    /// When the courier first takes it to the door: that afternoon.
    private var firstAttempt: Date {
        placedAt.addingTimeInterval(76 * Self.hour)
    }

    /// When the courier tries again, after no one was at the door: the next day.
    private var secondAttempt: Date {
        firstAttempt.addingTimeInterval(Self.day)
    }

    /// When a courier collects the items being returned: in the slot the return's steps booked, or, for an order
    /// shown with its return already asked for, the day after.
    private var pickup: Date {
        bookedPickup ?? (changedAt ?? now).addingTimeInterval(Self.day)
    }
}
