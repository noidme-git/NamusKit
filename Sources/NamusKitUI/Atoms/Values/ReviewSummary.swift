import Foundation
import SwiftUI

/// What a review row shows of one person's review: their rating, its title and words, who wrote it and when, what
/// was verified about them, the variant they reviewed, their photos, how many others it helped, and whether the
/// person reading reported it.
///
/// The app passes in everything as it has it; the kit adds nothing but this person's own Helpful while it's on, so the
/// row never shows a rating, a name or a count the app didn't give. The rating is a whole number on the review's scale,
/// from 1 to ``maximum``; one off the scale is drawn on it. ``otherHelpfulCount`` leaves the person reading out: the
/// row counts them while their Helpful is on, so the count follows their tap at once. Where the app's own count holds
/// them, once they've said the review helped them, the app takes them away, as below.
///
/// ```swift
/// ReviewSummary(
///     id: review.id,
///     rating: review.stars,
///     title: Text(verbatim: review.headline),
///     body: Text(verbatim: review.text),
///     author: Text(verbatim: review.authorName),
///     date: review.createdAt,
///     verification: review.isVerifiedPurchase ? .purchase : nil,
///     variant: review.variantName.map { Text(verbatim: $0) },
///     photos: review.photos.map { GalleryItem(id: $0.id, image: $0.reference) },
///     otherHelpfulCount: review.helpfulVotes - (review.isHelpfulToMe ? 1 : 0)
/// )
/// ```
///
/// Pure value code: it writes nothing to the log. The row writes what people do to it with the review's identifier
/// redacted, and never its words, its author or its photos.
public struct ReviewSummary: Sendable, Equatable, Identifiable {
    /// The review's identifier. The kit's logs write it only redacted.
    public var id: String
    /// The writer's rating, from 1 to ``maximum``.
    public var rating: Int
    /// The highest rating on the review's scale, such as 5 for five stars.
    public var maximum: Int
    /// The review's title; nil for none.
    public var title: Text?
    /// What the writer wrote; nil for a rating without words.
    public var body: Text?
    /// Who wrote it, as the app names them, such as their first name or "A buyer".
    public var author: Text
    /// When it was written.
    public var date: Date
    /// What the app verified about the writer, such as that they bought what they reviewed; nil for nothing.
    public var verification: VerificationKind?
    /// The variant the writer reviewed, as the app words it, such as the size and colour they bought: "Size M, Navy";
    /// nil for none, or where the thing reviewed has no variants.
    public var variant: Text?
    /// The writer's photos and videos, in order.
    public var photos: [GalleryItem]
    /// How many other people found it helpful, leaving out the person reading, whom the row counts while their
    /// Helpful is on.
    public var otherHelpfulCount: Int
    /// Whether the person reading has reported it.
    public var isReported: Bool

    /// Creates a review summary.
    ///
    /// - Parameters:
    ///   - id: The review's identifier.
    ///   - rating: The writer's rating, from 1 to `maximum`.
    ///   - maximum: The highest rating on the scale; 5 by default.
    ///   - title: The review's title; none by default.
    ///   - body: What the writer wrote; none by default.
    ///   - author: Who wrote it, as the app names them.
    ///   - date: When it was written.
    ///   - verification: What the app verified about the writer; nothing by default.
    ///   - variant: The variant the writer reviewed, such as the size and colour they bought; none by default.
    ///   - photos: The writer's photos and videos; none by default.
    ///   - otherHelpfulCount: How many other people found it helpful, leaving out the person reading; none by
    ///     default.
    ///   - isReported: Whether the person reading has reported it; false by default.
    public init(
        id: String,
        rating: Int,
        maximum: Int = 5,
        title: Text? = nil,
        body: Text? = nil,
        author: Text,
        date: Date,
        verification: VerificationKind? = nil,
        variant: Text? = nil,
        photos: [GalleryItem] = [],
        otherHelpfulCount: Int = 0,
        isReported: Bool = false
    ) {
        self.id = id
        self.rating = rating
        self.maximum = maximum
        self.title = title
        self.body = body
        self.author = author
        self.date = date
        self.verification = verification
        self.variant = variant
        self.photos = photos
        self.otherHelpfulCount = otherHelpfulCount
        self.isReported = isReported
    }
}
