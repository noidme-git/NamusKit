import NamusKitUITesting
import Testing

/// Where the kit's sources hide views from VoiceOver, read as text: `viewAccessibility(_:)` is the one place the kit's
/// views apply their accessibility, so the tests, which read what each view applies, see every view VoiceOver skips.
struct ViewAccessibilitySourceTests {
    /// The seam's own file, the one place SwiftUI's hiding modifier is called.
    static let owner = "Atoms/Accessibility/ViewAccessibility.swift"

    /// A loading button's spinner and the copy of its label beneath it were hidden with SwiftUI's own modifier, which
    /// no test could see, so a label of words alone lost its name to VoiceOver while every test passed.
    @Test("Views are hidden from VoiceOver only through viewAccessibility, so the tests see every view it skips")
    func hiddenOnlyThroughTheSeam() throws {
        let hidden = try KitSources.files(withExtension: "swift").filter { $0.path != Self.owner }.flatMap { file in
            file.text.split(separator: "\n", omittingEmptySubsequences: false).enumerated().compactMap { index, line in
                let code = line.firstRange(of: "//").map { line[..<$0.lowerBound] } ?? line[...]
                return code.contains(".accessibilityHidden(") ? "\(file.path):\(index + 1)" : nil
            }
        }
        #expect(hidden.isEmpty, "hidden with SwiftUI's modifier, not viewAccessibility(.hidden): \(hidden)")
    }
}
