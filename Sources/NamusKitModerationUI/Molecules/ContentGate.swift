import NamusKitModeration
import SwiftUI

extension View {
    /// Shows this view only where the visibility policy says to show it as it is.
    ///
    /// For `ContentVisibility.show` the view is shown unchanged. For `ContentVisibility.hide(_:)` it isn't drawn at
    /// all: it takes no room, takes no taps, and VoiceOver doesn't reach it, so a list or a feed closes up around it.
    /// Content behind a `ContentVisibility.warn(_:)` is concealed in the same way, as the kit has no look yet for
    /// showing it past a warning.
    ///
    /// ```swift
    /// PostRow(post)
    ///     .contentGate(policy.visibility(of: subject, text: post.text, blocks: blocks.snapshot, deny: denyList))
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
