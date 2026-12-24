import NamusKitModeration
import SwiftUI

extension View {
    /// Shows this view only where the visibility policy says to show it as it is.
    ///
    /// For `ContentVisibility.show` the view is shown unchanged. For `ContentVisibility.hide(_:)` it isn't drawn at
    /// all: it takes no room, takes no taps, and VoiceOver doesn't reach it. Content behind a
    /// `ContentVisibility.warn(_:)` is concealed in the same way, as the kit has no look yet for showing it past a
    /// warning.
    ///
    /// Gate content inside one view, such as a post's photo or a message's body:
    ///
    /// ```swift
    /// VStack(alignment: .leading) {
    ///     Text(post.text)
    ///     PostPhoto(photo)
    ///         .contentGate(policy.visibility(
    ///             of: .media(photo.hash, in: post.address, owner: post.author),
    ///             labels: labels,
    ///             blocks: blocks.snapshot,
    ///             deny: deny
    ///         ))
    /// }
    /// ```
    ///
    /// Don't gate the rows of a list or a feed: a hidden row would be no view at all, and a `List` or a lazy stack
    /// whose rows can be none builds every row to count them, however many are off screen. Drop what the policy
    /// doesn't show from the data before its `ForEach` instead, once when the data, the blocks, the labels or the deny
    /// list change rather than in `body`. Keep only `.show`, so content behind a warning is concealed there as the gate
    /// conceals it:
    ///
    /// ```swift
    /// shownPosts = posts.filter { post in
    ///     policy.visibility(
    ///         of: .item(post.address, owner: post.author),
    ///         text: post.text,
    ///         labels: labels,
    ///         blocks: blocks.snapshot,
    ///         deny: deny
    ///     ) == .show
    /// }
    /// ```
    ///
    /// It writes nothing to the log: the policy's caller logs what it decided.
    ///
    /// - Parameter visibility: What the policy decided for the content's subject.
    @ViewBuilder
    public func contentGate(_ visibility: ContentVisibility) -> some View {
        if visibility == .show {
            self
        }
    }
}
