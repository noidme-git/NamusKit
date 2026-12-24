import Foundation

/// An allowance the app counts, such as contacts a member may unlock this month, likes left today, or boosts.
///
/// The kit shows only the app's own numbers: it never counts down by itself, never makes up a shortage, and shows a
/// renewal or an end only at the date the app gives.
///
/// ```swift
/// let contacts = Quota.limited(remaining: 3, total: 10, renewalDate: firstOfNextMonth)
/// let boosts = Quota.limited(remaining: 2, total: 5, endDate: package.lastDay)
/// let likes = Quota.limited(remaining: 5)
/// let messages = Quota.unlimited
/// ```
public enum Quota: Sendable, Hashable {
    /// As many as the person likes.
    case unlimited
    /// `remaining` left, out of `total` each time it renews, when the app shows a total; it renews at `renewalDate`,
    /// or ends without renewing at `endDate`, such as a package's last day, when the app gives one.
    case limited(remaining: Int, total: Int? = nil, renewalDate: Date? = nil, endDate: Date? = nil)

    /// Whether none is left.
    package var isExhausted: Bool {
        shownRemaining == 0
    }

    /// How many are left, as the views show it: never below zero, nor above the total; nil when unlimited.
    var shownRemaining: Int? {
        guard case .limited(let remaining, let total, _, _) = self else { return nil }
        let atMost = total.map { max($0, 0) } ?? Int.max
        return min(max(remaining, 0), atMost)
    }

    /// The fraction left, from 0 to 1, as a meter shows it; nil when unlimited or when there's no total above zero.
    var fractionRemaining: Double? {
        guard case .limited(_, let total?, _, _) = self, total > 0, let shownRemaining else { return nil }
        return Double(shownRemaining) / Double(total)
    }
}

extension Quota {
    /// Which part of its range an allowance is in: what the kit's logs write of it, never the counts.
    enum Band: Hashable, Sendable, CaseIterable {
        /// Some are left.
        case some
        /// None are left.
        case none
        /// As many as the person likes.
        case unlimited
    }

    /// The band this allowance is in.
    var band: Band {
        if case .unlimited = self {
            return .unlimited
        }
        return isExhausted ? .none : .some
    }
}
