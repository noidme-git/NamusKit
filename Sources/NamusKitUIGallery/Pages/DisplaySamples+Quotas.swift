import NamusKitUI
import SwiftUI

/// The samples of the allowance meter: one that renews in hours, in days, or on a day a month out; one used up; one
/// with no limit; and one that ends on its last day without renewing.
extension DisplaySampleView {
    /// How long a day is, in seconds.
    private static let day: TimeInterval = 24 * 60 * 60

    /// The last day the samples' boosts are valid: 30 December 2026, a month after the gallery's moment, fixed so the
    /// meter says the same day whenever it's drawn.
    static let boostsEnd = moment.addingTimeInterval(30 * day)

    /// One of the samples of the allowance meter; nothing for the other samples, which the group's view draws.
    @ViewBuilder
    func quotaSample(_ sample: DisplaySample) -> some View {
        switch sample {
        case .quotaMeter:
            RenewingQuotaSample()
        case .quotaMeterRenewsInDays:
            // In its last week, the days until it renews: "Renews in 5 days".
            RenewingQuotaSample(renewsAfter: 5 * Self.day)
        case .quotaMeterRenewsOn:
            // A month out, the day it renews: "Renews on" and the day.
            RenewingQuotaSample(renewsAfter: 30 * Self.day)
        case .quotaMeterExhausted:
            QuotaMeter(.limited(remaining: 0, total: 30), noun: Text(verbatim: "Contacts you can view"))
        case .quotaMeterUnlimited:
            QuotaMeter(.unlimited, noun: Text(verbatim: "Likes"))
        case .quotaMeterValidTill:
            // A package that ends without renewing: "Valid till" and its last day.
            QuotaMeter(.limited(remaining: 2, total: 5, endDate: Self.boostsEnd), noun: Text(verbatim: "Boosts"))
        default:
            EmptyView()
        }
    }
}

/// An allowance that renews `renewsAfter` from when it first appears, four hours by default, so it counts down rather
/// than starting again at each update; renewing in its last week, it says how many days are left, and further out,
/// the day it renews.
private struct RenewingQuotaSample: View {
    var renewsAfter: TimeInterval = 4 * 60 * 60

    @State private var start = Date.now

    var body: some View {
        QuotaMeter(
            .limited(remaining: 3, total: 5, renewalDate: start.addingTimeInterval(renewsAfter)),
            noun: Text(verbatim: "Highlights")
        )
    }
}
