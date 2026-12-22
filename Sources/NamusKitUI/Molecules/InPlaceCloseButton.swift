import SwiftUI

/// The X that closes something shown in place, such as a banner or a tip: the kit's borderless ``IconButton`` at the
/// small control size, in `tone`, named "Close" in the kit's own strings, with Voice Control answering to "Dismiss"
/// too. `close` is the component's own step, so the component writes the close to its log and goes as it goes. The one
/// place this X is drawn, so everything closed in place looks, reads and answers alike.
///
/// - Used by: ``Banner``, ``TipCardStyle``.
struct InPlaceCloseButton: View {
    /// The tone the X is drawn in: one that reads on the surface it sits on.
    let tone: Tone
    /// What tapping it does.
    let close: @MainActor () -> Void

    var body: some View {
        IconButton(
            title: Text(KitWords.close),
            otherNames: [Text(KitWords.dismiss)],
            systemImage: "xmark",
            style: .borderless(tone),
            role: .close
        ) {
            close()
        }
        .controlSize(.small)
    }
}
