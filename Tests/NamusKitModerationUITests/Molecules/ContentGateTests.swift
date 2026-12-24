import NamusKitModeration
import NamusKitModerationUI
import SwiftUI
import Testing

/// What the content gate draws for each answer of the visibility policy: the content for show, and nothing at all
/// for hide, nor for a warning, which conceals as hide does until the owner approves a look for content past one.
///
/// Each test draws the gated content off screen, as NamusKitUI's view tests do: a drawing runs the content's
/// `onAppear` only when the content is in what's drawn.
@MainActor
struct ContentGateTests {
    @Test("Content the policy shows is drawn as it is")
    func showDrawsTheContent() {
        #expect(isDrawn(behind: .show))
    }

    @Test("Content the policy hides isn't drawn, whatever the reason", arguments: ContentVisibility.HideReason.allCases)
    func hideDrawsNothing(reason: ContentVisibility.HideReason) {
        #expect(isDrawn(behind: .hide(reason)) == false)
    }

    @Test("Content behind a warning is concealed as hidden content is, whoever set the warning",
          arguments: ContentWarning.Source.allCases)
    func warningConcealsAsHide(source: ContentWarning.Source) {
        #expect(isDrawn(behind: .warn(ContentWarning(reason: "Graphic", source: source))) == false)
    }

    /// Whether content gated by `visibility` is drawn.
    private func isDrawn(behind visibility: ContentVisibility) -> Bool {
        let seen = Seen()
        let renderer = ImageRenderer(
            content: Color.primary
                .frame(width: 40, height: 40)
                .onAppear { seen.isDrawn = true }
                .contentGate(visibility)
        )
        _ = renderer.cgImage
        return seen.isDrawn
    }

    /// Where the drawing notes that the content appeared.
    private final class Seen {
        var isDrawn = false
    }
}
