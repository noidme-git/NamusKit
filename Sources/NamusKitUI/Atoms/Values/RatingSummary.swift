/// What people rated something, in sum: the average, how many rated it, and how many gave each rating.
///
/// The app passes in the numbers it has; the kit only shows them. An average that isn't finite counts as 0 and one
/// outside the scale is pulled onto it, a negative count counts as none, and the distribution keeps only ratings on
/// the scale with at least one vote, so the views never draw a star more than full or a bar longer than its track.
///
/// ```swift
/// let summary = RatingSummary(average: 4.3, count: 1204, distribution: [5: 800, 4: 250, 3: 90, 2: 30, 1: 34])
/// summary.share(ofRating: 5) // about 0.66
/// ```
public struct RatingSummary: Sendable, Hashable {
    /// The average rating, from 0 to ``maximum``.
    public let average: Double
    /// How many people rated it; never negative.
    public let count: Int
    /// How many people gave each rating, keyed by the rating, from 1 to ``maximum``.
    public let distribution: [Int: Int]
    /// The highest rating on the scale, such as 5 for five stars; at least 1.
    public let maximum: Int

    /// Creates a summary of ratings.
    ///
    /// - Parameters:
    ///   - average: The average rating; pulled onto the scale from 0 to `maximum`, and 0 when it isn't finite (not a
    ///     number, or infinite either way), since no count of ratings averages to that.
    ///   - count: How many people rated it; 0 when negative.
    ///   - distribution: How many people gave each rating, keyed by the rating. Ratings off the scale and counts below
    ///     1 are left out. Empty by default, for a summary without a histogram.
    ///   - maximum: The highest rating on the scale; 5 by default, and at least 1.
    public init(average: Double, count: Int, distribution: [Int: Int] = [:], maximum: Int = 5) {
        let maximum = max(maximum, 1)
        self.maximum = maximum
        self.average = average.isFinite ? min(max(average, 0), Double(maximum)) : 0
        self.count = max(count, 0)
        self.distribution = distribution.filter { rating, votes in (1...maximum).contains(rating) && votes > 0 }
    }

    /// Whether nobody has rated it yet, so the views show "No ratings yet" rather than an average of nothing.
    public var isEmpty: Bool {
        count == 0
    }

    /// The share of the ratings in ``distribution`` that gave `rating`, from 0 to 1: the length of its bar in a
    /// histogram.
    ///
    /// - Parameter rating: A rating on the scale, such as 5 for five stars.
    /// - Returns: The rating's votes over all the votes in the distribution; 0 when the distribution is empty or
    ///   `rating` isn't in it.
    public func share(ofRating rating: Int) -> Double {
        // Summed as Double, so counts near Int.max can't overflow.
        let total = distribution.values.reduce(0.0) { $0 + Double($1) }
        guard total > 0, let votes = distribution[rating] else { return 0 }
        return Double(votes) / total
    }
}
