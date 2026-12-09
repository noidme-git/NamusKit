import SwiftUI
import Testing
@testable import NamusKitUI

struct ContrastFailureTests {
    /// The standard light palette, which reads: each test breaks one pair of it.
    let readable = Theme.standard.palette(for: .light)

    @Test("A readable palette has no failures")
    func noFailures() {
        #expect(readable.contrastFailures(in: .light).isEmpty)
    }

    @Test("Text that doesn't read on a surface is reported with both roles")
    func reportsTextOnASurface() throws {
        var palette = readable
        palette.secondaryText = palette.fill
        let failures = palette.contrastFailures(in: .light)
        let failure = try #require(
            failures.first { $0.foregroundRole == "secondaryText" && $0.backgroundRole == "fill" }
        )
        #expect(failure.foreground == palette.fill)
        #expect(failure.background == palette.fill)
        #expect(failure.ratio == 1)
        #expect(failure.requirement == .text)
        #expect(failure.appearance == .light)
    }

    @Test("A tone's content is checked on its fill")
    func checksContentOnFill() {
        var palette = readable
        palette.danger.onFill = palette.danger.fill
        let roles = palette.contrastFailures(in: .light).map { "\($0.foregroundRole) on \($0.backgroundRole)" }
        #expect(roles == ["danger.onFill on danger.fill"])
    }

    @Test("A tone's text is checked on its own surface")
    func checksTextOnTheToneSurface() {
        var palette = readable
        palette.warning.surface = palette.warning.text
        let failures = palette.contrastFailures(in: .light)
        #expect(failures.contains { $0.foregroundRole == "warning.text" && $0.backgroundRole == "warning.surface" })
    }

    @Test("The icon colour needs only the non-text minimum")
    func iconNeedsLess() {
        var palette = readable
        palette.icon = 0x727272
        let ratio = palette.icon.contrastRatio(with: palette.fill)
        #expect(ratio > 3)
        #expect(ratio < 4.5)
        #expect(palette.contrastFailures(in: .light).isEmpty)
    }

    @Test("A control's outline needs the non-text minimum on every background, surface and fill")
    func checksTheOutline() {
        var palette = readable
        palette.outline = palette.separator
        let failures = palette.contrastFailures(in: .light).filter { $0.foregroundRole == "outline" }
        #expect(failures.isEmpty == false)
        #expect(failures.allSatisfy { $0.requirement == .nonText })
        #expect(failures.contains { $0.backgroundRole == "fill" })
    }

    @Test("Increased contrast checks text at 7:1")
    func increasedContrastNeedsMore() {
        var palette = readable
        palette.secondaryText = 0x595959
        #expect(palette.contrastFailures(in: .light).isEmpty)
        let failures = palette.contrastFailures(in: Appearance(colorScheme: .light, contrast: .increased))
        #expect(failures.contains { $0.foregroundRole == "secondaryText" && $0.requirement == .enhancedText })
        #expect(failures.contains { $0.foregroundRole == "icon" && $0.requirement == .enhancedLargeText })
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

    @Test("Each failure names the appearance it was checked in")
    func namesTheAppearance() {
        var palette = readable
        palette.primaryText = palette.background
        let appearance = Appearance(colorScheme: .dark, contrast: .increased)
        let failures = palette.contrastFailures(in: appearance)
        #expect(failures.isEmpty == false)
        #expect(failures.allSatisfy { $0.appearance == appearance })
        #expect(failures.first?.description.hasSuffix("(dark, increased contrast)") == true)
    }
}
