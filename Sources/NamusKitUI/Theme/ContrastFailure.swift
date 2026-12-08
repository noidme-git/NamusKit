import SwiftUI

/// A foreground colour drawn on a background with less contrast than it needs.
///
/// ``Palette/contrastFailures(at:)`` and ``Theme/contrastFailures()`` return these. Each names the two roles, so a
/// failing check reads like `secondaryText #8A8A8E on fill #E5E5EA is 2.93:1, needs 4.5:1 (light)`.
public struct ContrastFailure: Sendable, Hashable, CustomStringConvertible {
    /// The foreground's role, such as `secondaryText` or `accent.onFill`.
    public let foregroundRole: String
    /// The background's role, such as `surface` or `accent.fill`.
    public let backgroundRole: String
    /// The foreground colour.
    public let foreground: SRGBColor
    /// The background colour.
    public let background: SRGBColor
    /// The contrast ratio between them.
    public let ratio: Double
    /// The requirement the pair falls short of.
    public let requirement: ContrastRequirement
    /// The appearance of the palette, when the failure comes from a theme's check.
    public let appearance: Appearance?

    /// The failure in words.
    public var description: String {
        let measured = (ratio * 100).rounded(.down) / 100
        var text = "\(foregroundRole) \(foreground) on \(backgroundRole) \(background) is \(measured):1, needs \(requirement)"
        if let appearance {
            text += " (\(appearance))"
        }
        return text
    }
}

extension Palette where Value == SRGBColor {
    /// The pairs of this palette that read with less contrast than they need.
    ///
    /// Every text colour is checked on every background, surface, fill and tone surface; each tone's text on the
    /// neutral surfaces and its own surface; and each tone's content on its fill. Text needs 4.5:1 and
    /// ``tertiaryText`` 3:1, or 7:1 and 4.5:1 for a palette made for increased contrast.
    ///
    /// - Parameter contrast: The contrast the palette is meant for.
    /// - Returns: The failing pairs, or an empty array when every pair reads.
    public func contrastFailures(at contrast: ColorSchemeContrast = .standard) -> [ContrastFailure] {
        contrastFailures(at: contrast, appearance: nil)
    }

    func contrastFailures(at contrast: ColorSchemeContrast, appearance: Appearance?) -> [ContrastFailure] {
        let text: ContrastRequirement = contrast == .increased ? .enhancedText : .text
        let nonText: ContrastRequirement = contrast == .increased ? .enhancedLargeText : .nonText
        let neutral: [(String, SRGBColor)] = [
            ("background", background),
            ("groupedBackground", groupedBackground),
            ("surface", surface),
            ("secondarySurface", secondarySurface),
            ("fill", fill),
        ]
        let tones = Tone.allCases.map { ("\($0)", self[$0]) }
        let everySurface = neutral + tones.map { ("\($0.0).surface", $0.1.surface) }

        var pairs: [(String, SRGBColor, String, SRGBColor, ContrastRequirement)] = []
        for (backgroundRole, background) in everySurface {
            pairs.append(("primaryText", primaryText, backgroundRole, background, text))
            pairs.append(("secondaryText", secondaryText, backgroundRole, background, text))
            pairs.append(("tertiaryText", tertiaryText, backgroundRole, background, nonText))
        }
        for (name, colors) in tones {
            pairs.append(("\(name).onFill", colors.onFill, "\(name).fill", colors.fill, text))
            for (backgroundRole, background) in neutral + [("\(name).surface", colors.surface)] {
                pairs.append(("\(name).text", colors.text, backgroundRole, background, text))
            }
        }
        return pairs.compactMap { foregroundRole, foreground, backgroundRole, background, requirement in
            let ratio = foreground.contrastRatio(with: background)
            guard !requirement.isMet(by: ratio) else { return nil }
            return ContrastFailure(
                foregroundRole: foregroundRole,
                backgroundRole: backgroundRole,
                foreground: foreground,
                background: background,
                ratio: ratio,
                requirement: requirement,
                appearance: appearance
            )
        }
    }
}
