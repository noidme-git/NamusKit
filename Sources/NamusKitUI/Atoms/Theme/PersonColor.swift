import SwiftUI

extension ResolvedTheme {
    /// The colour of the person `seed` stands for, as text or a mark on the surface the theme draws for `role`, with
    /// the accessibility settings here applied: one hue that is theirs wherever the kit draws them, so their avatar's
    /// initials, their name over their messages in a group and the bar of a quote of theirs agree.
    ///
    /// The hue comes from the seed alone, the same on every device and every launch: pass a stable identifier, not a
    /// name that can change. The colour is deep in a light appearance and bright in a dark one, and moves only as far
    /// as it must to read on the role's surface at the theme's text contrast: WCAG AA (4.5:1), or AAA (7:1) with
    /// Increase Contrast and in the high-contrast family, and never below the palette's own quietest text. On a role
    /// the theme doesn't fill, such as glass or an outlined card, it reads on every neutral surface of the palette.
    ///
    /// ```swift
    /// @Environment(\.resolvedTheme) private var theme
    ///
    /// Text(author.name)
    ///     .foregroundStyle(theme.personColor(seed: author.id, on: .incomingBubble))
    /// ```
    ///
    /// Don't show who someone is by colour alone: put their name or avatar beside it. Two people can share a hue.
    ///
    /// - Parameters:
    ///   - seed: What picks the hue: a stable identifier of the person.
    ///   - role: The surface the colour is drawn on.
    /// - Returns: A colour that follows the appearance it's drawn in.
    public func personColor(seed: String, on role: SurfaceRole) -> Color {
        let hue = PersonColor.hue(for: seed)
        let settings = settings
        let theme = theme
        return Color(AdaptiveColor(values: AppearanceValues { appearance in
            theme.personColor(hue: hue, on: role, in: appearance, settings: settings)
        }))
    }
}

extension Theme {
    /// The exact colour of the person `seed` stands for on the surface this theme draws for `role`, in `appearance`,
    /// as ``ResolvedTheme/personColor(seed:on:)`` draws it with no accessibility setting on: for contrast checks,
    /// tests and exporting.
    ///
    /// - Parameters:
    ///   - seed: What picks the hue: a stable identifier of the person.
    ///   - role: The surface the colour is drawn on.
    ///   - appearance: The appearance it's drawn in.
    public func personColor(seed: String, on role: SurfaceRole, in appearance: Appearance) -> SRGBColor {
        personColor(hue: PersonColor.hue(for: seed), on: role, in: appearance, settings: .standard)
    }

    /// The person's colour of `hue` on `role`'s surface in `appearance`, with `settings`.
    func personColor(
        hue: Int,
        on role: SurfaceRole,
        in appearance: Appearance,
        settings: AccessibilityPreferences
    ) -> SRGBColor {
        let palette = palette(for: appearance)
        let look = SurfaceLook(SurfaceRequest(role: role), in: self, appearance: appearance, settings: settings)
        let backgrounds: [SRGBColor] = if look.liquidGlass == nil, case .color(let fill)? = look.fill {
            [fill]
        } else {
            PersonColor.neutralSurfaces(of: palette)
        }
        return PersonColor.color(
            hue: hue,
            on: backgrounds,
            in: appearance,
            reaching: textContrast(in: appearance),
            palette: palette
        )
    }
}

/// The one owner of a person's colour: their hue, worked out from a seed, and the shades of it the kit draws.
///
/// A person's own surface and the colour on it are ``surface(hue:in:)`` and ``color(hue:on:in:reaching:palette:)``,
/// paired as ``PersonColors`` through the theme's ``Theme/personColors(hue:)``, as an avatar draws them; names and
/// quote bars take the same hue through ``ResolvedTheme/personColor(seed:on:)``. Pure maths: it reads no environment
/// and writes nothing to the log.
enum PersonColor {
    /// The lightness and chroma a person's colour starts from before it's moved to read: a deep shade in a light
    /// appearance, a bright one in a dark one.
    static func start(hue: Int, isDark: Bool) -> OKLCH {
        let radians = Double(hue) * .pi / 180
        return isDark
            ? OKLCH(lightness: 0.90, chroma: 0.08, hue: radians)
            : OKLCH(lightness: 0.42, chroma: 0.12, hue: radians)
    }

    /// A stable hue for `seed`, in whole degrees from 0 to 359: FNV-1a over its UTF-8 bytes, the same on every device
    /// and every launch (Swift's own hashing changes between launches).
    static func hue(for seed: String) -> Int {
        var hash: UInt64 = 0xCBF2_9CE4_8422_2325
        for byte in seed.utf8 {
            hash = (hash ^ UInt64(byte)) &* 0x0000_0100_0000_01B3
        }
        return Int(hash % 360)
    }

    /// A quiet surface in `hue` for `appearance`: a soft tint in a light appearance, a dim one in a dark one, such as
    /// an avatar's circle.
    static func surface(hue: Int, in appearance: Appearance) -> SRGBColor {
        let radians = Double(hue) * .pi / 180
        return appearance.isDark
            ? OKLCH(lightness: 0.40, chroma: 0.09, hue: radians).srgb
            : OKLCH(lightness: 0.90, chroma: 0.06, hue: radians).srgb
    }

    /// The shade of `hue` that reads as text on every one of `backgrounds` in `appearance`: at `requirement`, the
    /// contrast the theme's text reads at there, and at least as well as `palette`'s quietest text does on its own
    /// surfaces, when a palette is given.
    static func color(
        hue: Int,
        on backgrounds: [SRGBColor],
        in appearance: Appearance,
        reaching requirement: ContrastRequirement,
        palette: Palette<SRGBColor>? = nil
    ) -> SRGBColor {
        let quietestText = palette.map { $0.secondaryText.lowestContrast(against: neutralSurfaces(of: $0)) } ?? 0
        let target = max(requirement.minimumRatio + PaletteGenerator.margin, quietestText)
        return start(hue: hue, isDark: appearance.isDark).adjusted(toReach: target, against: backgrounds)
    }

    /// The neutral backgrounds and surfaces of `palette`: what shows behind a surface the theme doesn't fill.
    static func neutralSurfaces(of palette: Palette<SRGBColor>) -> [SRGBColor] {
        [palette.background, palette.groupedBackground, palette.surface, palette.secondarySurface, palette.fill]
    }
}

/// A person's colours for one hue in one appearance: their quiet surface, and their colour on it, as ``PersonColor``
/// works them out. An avatar's circle and its initials or symbol are drawn in them.
struct PersonColors: Hashable, Sendable {
    /// The person's quiet surface, such as an avatar's circle.
    let background: SRGBColor
    /// The person's colour on it, such as an avatar's initials.
    let foreground: SRGBColor

    /// The colours of `hue`, in whole degrees, in `appearance`, the foreground reading on the background at
    /// `requirement`, the theme's text contrast there.
    init(hue: Int, appearance: Appearance, reaching requirement: ContrastRequirement) {
        background = PersonColor.surface(hue: hue, in: appearance)
        foreground = PersonColor.color(hue: hue, on: [background], in: appearance, reaching: requirement)
    }
}
