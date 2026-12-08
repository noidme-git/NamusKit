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
        let pair = "\(foregroundRole) \(foreground) on \(backgroundRole) \(background)"
        var text = "\(pair) is \(measured):1, needs \(requirement)"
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
        let neutralSurfaces = [
            RoleColor("background", background),
            RoleColor("groupedBackground", groupedBackground),
            RoleColor("surface", surface),
            RoleColor("secondarySurface", secondarySurface),
            RoleColor("fill", fill)
        ]
        let toneSurfaces = Tone.allCases.map { RoleColor("\($0).surface", self[$0].surface) }

        var pairs: [ContrastPair] = []
        for surface in neutralSurfaces + toneSurfaces {
            pairs.append(ContrastPair(RoleColor("primaryText", primaryText), on: surface, needs: text))
            pairs.append(ContrastPair(RoleColor("secondaryText", secondaryText), on: surface, needs: text))
            pairs.append(ContrastPair(RoleColor("tertiaryText", tertiaryText), on: surface, needs: nonText))
        }
        for tone in Tone.allCases {
            let colors = self[tone]
            let content = RoleColor("\(tone).onFill", colors.onFill)
            pairs.append(ContrastPair(content, on: RoleColor("\(tone).fill", colors.fill), needs: text))
            for surface in neutralSurfaces + [RoleColor("\(tone).surface", colors.surface)] {
                pairs.append(ContrastPair(RoleColor("\(tone).text", colors.text), on: surface, needs: text))
            }
        }
        return pairs.compactMap { $0.failure(in: appearance) }
    }
}

/// A palette colour and the name of its role.
private struct RoleColor {
    let role: String
    let color: SRGBColor

    init(_ role: String, _ color: SRGBColor) {
        self.role = role
        self.color = color
    }
}

/// A foreground on a background, and the contrast it needs there.
private struct ContrastPair {
    let foreground: RoleColor
    let background: RoleColor
    let requirement: ContrastRequirement

    init(_ foreground: RoleColor, on background: RoleColor, needs requirement: ContrastRequirement) {
        self.foreground = foreground
        self.background = background
        self.requirement = requirement
    }

    /// The failure, if the pair reads with less contrast than it needs.
    func failure(in appearance: Appearance?) -> ContrastFailure? {
        let ratio = foreground.color.contrastRatio(with: background.color)
        guard !requirement.isMet(by: ratio) else { return nil }
        return ContrastFailure(
            foregroundRole: foreground.role,
            backgroundRole: background.role,
            foreground: foreground.color,
            background: background.color,
            ratio: ratio,
            requirement: requirement,
            appearance: appearance
        )
    }
}
