import SwiftUI

/// The templates' centred layout for one purpose at a time: its content at the readable width, in the middle of the
/// screen while it's shorter than the screen, and scrolling from its top where it's taller, as at accessibility text
/// sizes.
///
/// The one owner of a centred screen: the frame draws the app's empty and failure content in it, so a pull to refresh
/// reaches them, and the templates that show one thing in the middle, such as an outcome, draw their content in it.
struct TemplateCentredColumn<Content: View>: View {
    /// The space at each side of the content.
    let inset: CGFloat
    @ViewBuilder let content: Content

    var body: some View {
        ScrollView {
            content
                .frame(maxWidth: .infinity)
                .padding(.horizontal, inset)
        }
        .defaultScrollAnchor(.center, for: .alignment)
    }
}
