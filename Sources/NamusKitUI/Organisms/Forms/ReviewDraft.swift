/// A review someone is writing: its rating, a title, their words and their photos, as a ``ReviewComposer`` edits it.
///
/// The app keeps it while the person writes, posts it through its own save, and checks it with its own rules: the kit
/// posts nothing and checks nothing. It sits with the composer, as its photos are a photo slot grid's.
///
/// ```swift
/// @State private var draft = ReviewDraft()
/// ```
public struct ReviewDraft: Sendable, Hashable {
    /// The rating, from 0, none yet, to the composer's most.
    public var rating: Int
    /// A line that sums the review up; empty for none.
    public var title: String
    /// The review in the person's own words, as they typed it. The kit's logs never write it.
    public var text: String
    /// The photos the person adds, in order, the first shown first; their uploads are the app's.
    public var photos: [PhotoSlotGrid.Photo]

    /// Creates a review draft; every part is empty unless given.
    ///
    /// - Parameters:
    ///   - rating: The rating, from 0 for none.
    ///   - title: A line that sums the review up.
    ///   - text: The review in the person's own words.
    ///   - photos: The photos the person adds, in order.
    public init(rating: Int = 0, title: String = "", text: String = "", photos: [PhotoSlotGrid.Photo] = []) {
        self.rating = rating
        self.title = title
        self.text = text
        self.photos = photos
    }

    /// A part of a review people fill in: what a ``ReviewComposer`` asks for, and what a form's focus moves between
    /// and scrolls to. A form of more than the review wraps the parts in its own fields, as in
    /// `case review(ReviewDraft.Part)`.
    public enum Part: Sendable, Hashable {
        /// The rating.
        case rating
        /// A line that sums the review up.
        case title
        /// The review in the person's own words.
        case text
        /// The person's photos.
        case photos
    }
}
