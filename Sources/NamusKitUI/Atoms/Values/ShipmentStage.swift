import SwiftUI

/// One stage of a shipment's tracking: a step, and anything that went wrong at it.
///
/// An exception is a problem the carrier reported at the stage, such as a failed delivery attempt or a held parcel.
/// ``ShipmentTimeline`` shows it in the app's words, above the stages, while its stage is the latest one reached,
/// whether or not the step itself failed.
///
/// ```swift
/// ShipmentStage(
///     ProgressStep(id: "out-for-delivery", title: Text("Out for delivery"), date: attempt, status: .current),
///     exception: Text("Delivery attempted. We'll try again tomorrow.")
/// )
/// ```
public struct ShipmentStage: Sendable, Equatable, Identifiable {
    /// The stage as a step of the shipment.
    public var step: ProgressStep
    /// A problem reported at the stage; nil when there's none.
    public var exception: Text?

    /// Creates a stage.
    ///
    /// - Parameters:
    ///   - step: The stage as a step of the shipment.
    ///   - exception: A problem reported at the stage; none by default.
    public init(_ step: ProgressStep, exception: Text? = nil) {
        self.step = step
        self.exception = exception
    }

    /// The stage's identifier: its step's.
    public var id: String {
        step.id
    }
}
