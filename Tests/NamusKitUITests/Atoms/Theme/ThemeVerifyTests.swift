import SwiftUI
import Testing
@testable import NamusKitUI

/// The theme contract: every built-in family keeps it, and a theme that breaks it says how.
struct ThemeVerifyTests {
    @Test("Every built-in family keeps the contract, in the system's colours and in a brand's",
          arguments: Theme.Family.allCases)
    func builtInFamilies(family: Theme.Family) {
        #expect(family.theme.verify().isEmpty)
        let brand = Brand(accent: 0x6B4FD8, tintsSurfaces: true, typography: Typography(design: .rounded))
        #expect(family.theme(brand: brand).verify() == [])
    }

    @Test("The family list is the six built-in themes, the default first")
    func familyList() {
        #expect(Theme.Family.allCases == [.glass, .solid, .elevated, .outlined, .immersive, .highContrast])
        #expect(Theme.Family.glass.theme == Theme())
        #expect(Theme.Family.highContrast.theme == .highContrast)
    }

    @Test("A palette made by hand that doesn't read fails, naming the pair")
    func palette() throws {
        let theme = Theme { appearance in
            var palette = Theme.glass.palette(for: appearance)
            palette.secondaryText = palette.surface
            return palette
        }
        let problems = theme.verify()
        #expect(!problems.isEmpty)
        let named = problems.contains { problem in
            guard case .contrast(let failure) = problem else { return false }
            return failure.foregroundRole == "secondaryText"
        }
        #expect(named)
    }

    @Test("Glass on the content layer and clear glass away from media are each found")
    func glass() {
        var surfaces = Theme.Surfaces.glass
        surfaces[.card] = .glass(.regular)
        surfaces[.bar] = .glass(.clear)
        let problems = Theme(surfaces: surfaces).verify()
        #expect(problems.contains(.glassOnContent(.card)))
        #expect(problems.contains(.clearGlassOffMedia(.bar)))
        #expect(!problems.contains(.glassOnContent(.bar)))
    }

    @Test("A component's overrides are checked too: a chip on glass, whose material sits on the content layer")
    func componentMaterial() {
        let chipOnGlass = Theme(components: Theme.Components(chip: ChipTokens(material: .glass(.regular))))
        #expect(chipOnGlass.verify() == [.glassOnContent(.chip)])
        let tinted = Theme(components: Theme.Components(chip: ChipTokens(selectedTone: .warning)))
        #expect(tinted.verify().isEmpty)
    }

    @Test("A part of the app's overrides are checked over the theme's own, as componentTokens(_:_:) draws them")
    func partOfTheAppOverrides() {
        let glassChips = Theme.Components(chip: ChipTokens(material: .glass(.regular)))
        #expect(Theme.glass.verify().isEmpty)
        #expect(Theme.glass.verify(overrides: glassChips) == [.glassOnContent(.chip)])
        // The theme's own components are still checked under a part of the app's that changes something else.
        let themed = Theme(components: glassChips)
        #expect(themed.verify(overrides: Theme.Components(chip: ChipTokens(spacing: 4))) == [.glassOnContent(.chip)])
        // The nearest layer wins: a part of the app that puts its chips back on a solid surface passes.
        let solidChips = Theme.Components(chip: ChipTokens(material: .solid(elevation: 0)))
        #expect(themed.verify(overrides: solidChips).isEmpty)
    }

    @Test("A part of the app's selected tone is measured as selected, in every appearance")
    func partOfTheAppSelectedTone() {
        // Nothing drawn in warning reads: only a chip selected in warning fails as a selected chip.
        let theme = Theme { appearance in
            var palette = Theme.glass.palette(for: appearance)
            palette.warning.text = palette.warning.surface
            palette.warning.onFill = palette.warning.fill
            return palette
        }
        func selectedChipFailures(_ problems: [Theme.Problem]) -> [String] {
            problems.compactMap { problem in
                guard case .contrast(let failure) = problem,
                      failure.foregroundRole == "chipTokens.selected.content" else { return nil }
                return failure.foregroundRole
            }
        }
        #expect(selectedChipFailures(theme.verify()).isEmpty)
        let warningChips = Theme.Components(chip: ChipTokens(selectedTone: .warning))
        #expect(!selectedChipFailures(theme.verify(overrides: warningChips)).isEmpty)
    }

    @Test("A surface whose content doesn't read on it fails under its role and state")
    func surfaceContrast() {
        // A tone whose text colour is its own quiet surface: nothing in that tone reads on it.
        let theme = Theme { appearance in
            var palette = Theme.glass.palette(for: appearance)
            palette.warning.text = palette.warning.surface
            return palette
        }
        let surfaces = theme.verify().compactMap { problem -> String? in
            guard case .contrast(let failure) = problem else { return nil }
            return failure.foregroundRole
        }
        #expect(surfaces.contains("card.warning.content"))
        #expect(surfaces.contains("warning.text"))
    }

    @Test("Each problem says what's wrong in words")
    func descriptions() {
        #expect("\(Theme.Problem.glassOnContent(.card))".contains("card"))
        #expect("\(Theme.Problem.clearGlassOffMedia(.bar))".contains("clear glass"))
    }
}
