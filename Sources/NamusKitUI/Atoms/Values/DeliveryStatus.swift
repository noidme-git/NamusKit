/// How far something a person sent has got, as its marks show it: a clock, one check, two checks, two checks in the
/// read colour, or a warning.
///
/// A display value: the app works it out from what its delivery code knows. With NamusKitSync, an outbox item's
/// `DeliveryState` maps as follows, and NamusKitUI never imports it:
///
/// | `DeliveryState` | `DeliveryStatus` |
/// |---|---|
/// | `queued`, `sending` | ``pending`` |
/// | `accepted` | ``sent`` |
/// | `delivered` | ``delivered`` |
/// | `read` | ``read`` |
/// | `failed` | ``failed`` |
///
/// Show ``read`` only when the recipient shares read receipts; the app knows whether they do. A voice clip's
/// "played" isn't a status: the clip's player shows it.
///
/// ```swift
/// let status: DeliveryStatus = message.isRead ? .read : .delivered
/// ```
public enum DeliveryStatus: Sendable, Hashable, CaseIterable {
    /// Not yet taken by a server or a nearby device: waiting to be sent, or being sent.
    case pending
    /// Taken by a server that holds it for the recipient, or passed on by a nearby device.
    case sent
    /// The recipient's device says it arrived.
    case delivered
    /// The recipient's device says they read it.
    case read
    /// Sending gave up; the person can try again.
    case failed
}
