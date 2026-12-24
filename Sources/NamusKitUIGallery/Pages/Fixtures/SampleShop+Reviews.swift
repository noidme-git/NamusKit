import NamusKitUI
import SwiftUI

/// One buyer's review of the shop's featured product, as its writer left it: plain words, so the pages draw them and
/// the tests look for them in the log.
struct SampleReview: Sendable, Equatable, Identifiable {
    /// The review's identifier.
    let id: String
    /// The writer's rating, from 1 to 5.
    let rating: Int
    /// The review's title; nil for none.
    var title: String?
    /// What the writer wrote; nil for a rating with a title only.
    var body: String?
    /// Who wrote it, as the shop names its buyers.
    let author: String
    /// How many days before the sample's moment it was written.
    let daysAgo: Int
    /// Whether the shop checked that the writer bought the product.
    var isVerified = true
    /// How many photos the writer added.
    var photos = 0
    /// How many other buyers found it helpful.
    let helpfulCount: Int
    /// What it talks about: identifiers of ``SampleShop/reviewTopics``.
    var topics: Set<String> = []

    /// The review as a row shows it.
    var summary: ReviewSummary {
        ReviewSummary(
            id: id,
            rating: rating,
            title: title.map { Text(verbatim: $0) },
            body: body.map { Text(verbatim: $0) },
            author: Text(verbatim: author),
            date: SampleShop.moment.addingTimeInterval(-Double(daysAgo) * 86_400),
            verification: isVerified ? .purchase : nil,
            photos: (0..<photos).map { index in
                GalleryItem(
                    id: "\(id)-photo-\(index)",
                    image: ImageReference(
                        id: "\(id)-photo-\(index)",
                        accessibilityLabel: Text(verbatim: "Buyer's photo \(index + 1)")
                    )
                )
            },
            otherHelpfulCount: helpfulCount
        )
    }
}

extension SampleShop {
    /// What the featured product's reviews talk about, as the reviews page offers them to filter by: an identifier and
    /// its words.
    static let reviewTopics: [(id: String, title: String)] = [
        ("fit", "Fit"), ("fabric", "Fabric"), ("colour", "Colour"), ("length", "Length"), ("washing", "Washing")
    ]

    /// Ten buyers' reviews of the featured product, from every star level; the first three are those its page shows.
    static let reviewSamples = [
        SampleReview(
            id: "r1", rating: 5, title: "Soft and true to size",
            body: "Washed it twice and the colour held. The cotton is light enough for summer.",
            author: "A buyer in Pune", daysAgo: 6, helpfulCount: 41, topics: ["fit", "fabric", "colour", "washing"]
        ),
        SampleReview(
            id: "r2", rating: 4, title: "Good, a little long",
            body: "Nice fabric. I'm short, so it fell below the knee.",
            author: "A buyer in Kochi", daysAgo: 19, helpfulCount: 12, topics: ["fit", "fabric", "length"]
        ),
        SampleReview(
            id: "r3", rating: 5, body: "Bought two more for my sisters.",
            author: "A buyer in Indore", daysAgo: 33, isVerified: false, helpfulCount: 3
        ),
        SampleReview(
            id: "r4", rating: 3, title: "Darker than the photos",
            body: "The indigo is closer to navy in daylight. The fabric itself is fine.",
            author: "A buyer in Mysuru", daysAgo: 9, photos: 1, helpfulCount: 8, topics: ["colour", "fabric"]
        ),
        SampleReview(
            id: "r5", rating: 5, title: "Cool through a long lunch",
            body: "Wore it all afternoon in the heat and stayed comfortable. The pockets are deep.",
            author: "A buyer in Nagpur", daysAgo: 2, helpfulCount: 19, topics: ["fabric"]
        ),
        SampleReview(
            id: "r6", rating: 2, title: "Shrank after one wash",
            body: "Followed the label and it still lost a size. Order one up.",
            author: "A buyer in Surat", daysAgo: 12, helpfulCount: 27, topics: ["fit", "washing"]
        ),
        SampleReview(
            id: "r7", rating: 4, title: "Neat stitching, snug sleeves",
            author: "A buyer in Guwahati", daysAgo: 25, helpfulCount: 2, topics: ["fit"]
        ),
        SampleReview(
            id: "r8", rating: 1, title: "A seam came apart",
            body: "The side seam opened the second time I wore it. I've asked for a return.",
            author: "A buyer in Ranchi", daysAgo: 4, helpfulCount: 15
        ),
        SampleReview(
            id: "r9", rating: 5, title: "The shade in the pictures",
            body: "Exactly the colour shown, and it looks richer in person.",
            author: "A buyer in Madurai", daysAgo: 15, photos: 2, helpfulCount: 6, topics: ["colour"]
        ),
        SampleReview(
            id: "r10", rating: 4, title: "Long enough for tall people",
            body: "I'm six feet tall and it ends just above the knee.",
            author: "A buyer in Shimla", daysAgo: 40, helpfulCount: 4, topics: ["fit", "length"]
        )
    ]
}
