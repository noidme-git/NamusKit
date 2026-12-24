import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// The names Voice Control answers to: a control that shows only a symbol answered to one name, with nothing to say
/// for the symbol people see.
@MainActor
struct VoiceControlTests {
    /// The words of `names`, as Voice Control hears them in English.
    private static func spoken(_ names: [ViewAccessibility.Words]) -> [String?] {
        names.map { words in
            if case .given(let text) = words { text.spokenWords } else { words.english }
        }
    }

    @Test("An icon button answers to its name, first, so Voice Control shows the name people read in its tooltip")
    func iconButton() {
        let button = IconButton(Text(verbatim: "Share"), systemImage: "square.and.arrow.up") {}
        #expect(Self.spoken(button.accessibility.inputLabels) == ["Share"])
        let applied = AppliedAccessibilityReading.values(in: button)
        #expect(applied.contains(button.accessibility))
    }

    @Test("A banner's close button answers to Close and to Dismiss, in the kit's words")
    func bannerClose() {
        let close = BannerCloseButton(isPresented: .constant(true), tone: .warning)
        let applied = AppliedAccessibilityReading.values(in: close)
        let names = applied.map(\.inputLabels).first { !$0.isEmpty } ?? []
        #expect(Self.spoken(names) == ["Close", "Dismiss"])
    }
}
