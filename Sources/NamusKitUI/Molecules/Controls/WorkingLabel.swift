import SwiftUI

/// A button's words while the app works on what the button asked, such as removing an extra or applying an offer: the
/// words keep their place, unseen, so the button keeps its width and nothing beside it moves, and the system's small
/// spinner shows over them.
///
/// It only draws. The button around it does the rest, as every waiting control in the kit does: it ignores taps while
/// the app works, gives VoiceOver "In progress" as its value, and announces it once as the work starts, as
/// ``InProgressAnnouncement`` says. VoiceOver skips the spinner, since the value says it.
///
/// - Made of: the button's words, and the system's spinner at the small control size.
/// - Used by: ``CartRow``'s add-ons' "Remove", and ``PromotionList``'s Apply and Remove,
///   and ``BundlePicker``'s add.
struct WorkingLabel: View {
    /// The button's words.
    let title: Text
    /// Whether the app works on what the button asked.
    let isWorking: Bool

    var body: some View {
        ZStack {
            title
                .opacity(isWorking ? 0 : 1)
            if isWorking {
                ProgressView()
                    .controlSize(.small)
                    .viewAccessibility(.hidden)
            }
        }
    }
}
