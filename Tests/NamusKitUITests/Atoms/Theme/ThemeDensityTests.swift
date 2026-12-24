import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A length at the theme's density: one owner, ``Theme/Density``, scales it and rounds it on its grid, whole points
/// for padding, spacing and other lengths, the 2-point grid for the sides of controls and marks.
struct ThemeDensityTests {
    /// A length at the regular density, and what it is at `density` on each grid.
    struct Scaled: Sendable {
        let density: Theme.Density
        let length: CGFloat
        let wholePoint: CGFloat
        let twoPoint: CGFloat
    }

    static let scaled = [
        Scaled(density: .regular, length: 15, wholePoint: 15, twoPoint: 16),
        Scaled(density: .compact, length: 15, wholePoint: 11, twoPoint: 12),
        Scaled(density: .comfortable, length: 15, wholePoint: 19, twoPoint: 18),
        Scaled(density: .compact, length: 13, wholePoint: 10, twoPoint: 10)
    ]

    @Test(
        "A length at a density is scaled and rounded on its grid: to a whole point, or to the 2-point grid",
        arguments: scaled
    )
    func length(_ scaled: Scaled) {
        #expect(scaled.density.length(scaled.length, on: .wholePoint) == scaled.wholePoint)
        #expect(scaled.density.length(scaled.length, on: .twoPoint) == scaled.twoPoint)
    }

    @Test("A length below zero or not a number is none; on the 2-point grid nothing is under 2 points")
    func lengthFloors() {
        for density in Theme.Density.allCases {
            for length in [-4, 0, .nan] as [CGFloat] {
                #expect(density.length(length, on: .wholePoint) == 0, "\(density) \(length)")
                #expect(density.length(length, on: .twoPoint) == 2, "\(density) \(length)")
            }
            #expect(density.length(.infinity, on: .wholePoint) == .infinity)
        }
    }

    @Test("Padding at a density: each side to a whole point, a side below zero as none")
    func padding() {
        let padding = Theme.ControlPadding(vertical: 10, horizontal: 15)
        #expect(Theme.Density.regular.padding(padding) == padding)
        #expect(Theme.Density.compact.padding(padding) == Theme.ControlPadding(vertical: 8, horizontal: 11))
        #expect(Theme.Density.comfortable.padding(padding) == Theme.ControlPadding(vertical: 13, horizontal: 19))
        let negative = Theme.ControlPadding(vertical: -6, horizontal: .nan)
        #expect(Theme.Density.compact.padding(negative) == Theme.ControlPadding(vertical: 0, horizontal: 0))
    }

    @Test("The theme's own lengths take the same rule: its spacing, its controls' sizes and its least row height")
    func themeLengths() {
        let standard = Theme.Sizes.standard
        for density in Theme.Density.allCases {
            #expect(density.spacing.steps == Spacing.standard.steps.map { density.length($0, on: .twoPoint) })
            let sizes = standard.scaled(for: density)
            for size in [ControlSize.mini, .small, .regular, .large, .extraLarge] {
                #expect(sizes.controlSide(size) == density.length(standard.controlSide(size), on: .twoPoint))
                #expect(sizes.ringDiameter(size) == density.length(standard.ringDiameter(size), on: .twoPoint))
                #expect(sizes.controlPadding(size) == density.padding(standard.controlPadding(size)))
            }
            let rowHeight = density.length(HitArea.minimumSize, on: .wholePoint)
            #expect(density.minimumRowHeight == max(HitArea.minimumSize, rowHeight))
        }
    }

    /// Two identical token helpers and about a dozen inline copies each multiplied by the density's scale and rounded
    /// in their own way.
    @Test("Only the density scales a length by itself: no other code in the kit multiplies by its scale")
    func oneOwner() throws {
        // Simple word boundaries: Unicode's join "theme.density.scale" into one word.
        let scaling = /\b[Dd]ensity(?:\.\w+)?\.scale\b/.wordBoundaryKind(.simple)
        for file in try KitSources.files(withExtension: "swift") where file.path != "Atoms/Theme/ThemeDensity.swift" {
            for line in KitSources.code(of: file.text).split(separator: "\n") where line.contains(scaling) {
                Issue.record("\(file.path): \(line.trimmingCharacters(in: .whitespaces))")
            }
        }
    }
}
