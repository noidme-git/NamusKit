/// The words a test's field holds, as an app's state holds them.
@MainActor
package final class TypedWords {
    package var text: String

    /// Words that start as `text`.
    package init(text: String) {
        self.text = text
    }
}
