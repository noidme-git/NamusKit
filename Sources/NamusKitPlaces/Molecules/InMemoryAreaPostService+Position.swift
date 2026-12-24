import Foundation

extension InMemoryAreaPostService {
    /// Where a post stands in the order pages run in: newest first, and of two dated alike, the lower ID first.
    struct Position {
        let date: Date
        let id: String

        /// The position of `post`.
        init(_ post: AreaPost<Body>) {
            date = post.creationDate
            id = post.id.rawValue
        }

        /// The position a cursor it gave holds; nil for any other text.
        init?(_ cursor: AreaPost<Body>.Page.Cursor) {
            let parts = cursor.rawValue.split(separator: " ", maxSplits: 1, omittingEmptySubsequences: false)
            guard parts.count == 2, let seconds = TimeInterval(parts[0]), seconds.isFinite, !parts[1].isEmpty else {
                return nil
            }
            date = Date(timeIntervalSinceReferenceDate: seconds)
            id = String(parts[1])
        }

        /// The cursor that holds this position: the date's exact seconds, then the ID.
        var cursor: AreaPost<Body>.Page.Cursor? {
            AreaPost<Body>.Page.Cursor(rawValue: "\(date.timeIntervalSinceReferenceDate) \(id)")
        }

        /// Whether `post` comes after this position: older, or dated alike with a higher ID.
        func precedes(_ post: AreaPost<Body>) -> Bool {
            post.creationDate < date || (post.creationDate == date && post.id.rawValue > id)
        }
    }
}
