import SwiftUI
import Testing
@testable import NamusKitUI

struct ContrastFailureTests {
    /// The standard light palette, which reads: each test breaks one pair of it.
    let readable = Theme.standard.palette(for: .light)

    @Test("A readable palette has no failures")
    func noFailures() {
        #expect(readable.contrastFailures().isEmpty)
    }

    @Test("Text that doesn't read on a surface is reported with both roles")
    func reportsTextOnASurface() throws {
        var palette = readable
        palette.secondaryText = palette.fill
        let failures = palette.contrastFailures()
        let failure = try #require(
            failures.first { $0.foregroundRole == "secondaryText" && $0.backgroundRole == "fill" }
        )
        #expect(failure.foreground == palette.fill)
        #expect(failure.background == palette.fill)
        #expect(failure.ratio == 1)
        #expect(failure.requirement == .text)
        #expect(failure.appearance == nil)
    }

    @Test("A tone's content is checked on its fill")
    func checksContentOnFill() {
        var palette = readable
        palette.danger.onFill = palette.danger.fill
        let roles = palette.contrastFailures().map { "\($0.foregroundRole) on \($0.backgroundRole)" }
        #expect(roles == ["danger.onFill on danger.fill"])
    }

    @Test("A tone's text is checked on its own surface")
    func checksTextOnTheToneSurface() {
        var palette = readable
        palette.warning.surface = palette.warning.text
        let failures = palette.contrastFailures()
        #expect(failures.contains { $0.foregroundRole == "warning.text" && $0.backgroundRole == "warning.surface" })
    }

    @Test("Tertiary text needs only the non-text minimum")
    func tertiaryNeedsLess() {
        var palette = readable
        palette.tertiaryText = 0x727272
        let ratio = palette.tertiaryText.contrastRatio(with: palette.fill)
        #expect(ratio > 3)
        #expect(ratio < 4.5)
        #expect(palette.contrastFailures().isEmpty)
    }

    @Test("Increased contrast checks text at 7:1")
    func increasedContrastNeedsMore() {
        var palette = readable
        palette.secondaryText = 0x595959
        #expect(palette.contrastFailures(at: .standard).isEmpty)
        let failures = palette.contrastFailures(at: .increased)
        #expect(failures.contains { $0.foregroundRole == "secondaryText" && $0.requirement == .enhancedText })
        #expect(failures.contains { $0.foregroundRole == "tertiaryText" && $0.requirement == .enhancedLargeText })
    }

    @Test("A failure reads as roles, colours, its ratio and the requirement")
    func description() {
        let failure = ContrastFailure(
            foregroundRole: "secondaryText",
            backgroundRole: "fill",
            foreground: 0x8A8A8E,
            background: 0xE5E5EA,
            ratio: 2.93777,
            requirement: .text,
            appearance: .light
        )
        #expect(failure.description == "secondaryText #8A8A8E on fill #E5E5EA is 2.93:1, needs 4.5:1 (light)")
    }

    @Test("A theme's check names the appearance of each failure")
    func namesTheAppearance() {
        var palette = readable
        palette.primaryText = palette.background
        let appearance = Appearance(colorScheme: .dark, contrast: .increased)
        let failures = palette.contrastFailures(at: .standard, appearance: appearance)
        #expect(failures.isEmpty == false)
        #expect(failures.allSatisfy { $0.appearance == appearance })
        #expect(failures.first?.description.hasSuffix("(dark, increased contrast)") == true)
    }
}
