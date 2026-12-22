extension Theme {
    /// A way a theme breaks what the kit's views rely on, as ``verify(overrides:)`` finds it.
    public enum Problem: Sendable, Hashable, CustomStringConvertible {
        /// A colour reads with less contrast than it needs: a pair of the palette's, or what a surface carries on what
        /// the surface draws. A surface's failure names its role and state, such as `chip.selected.content` on
        /// `chip.selected.fill`.
        case contrast(ContrastFailure)
        /// A role on the content layer, or a component drawn on it, is drawn on Liquid Glass, which Apple keeps to
        /// the layer that floats over content.
        case glassOnContent(SurfaceRole)
        /// A role other than ``SurfaceRole/overlayOnMedia`` is drawn on clear glass, whose white content reads only
        /// over media dark enough for its dimming.
        case clearGlassOffMedia(SurfaceRole)
        /// At the narrowest width that counts as regular, the layout's side column, with the margins and the gutter
        /// at the theme's density, leaves the main column narrower than the narrowest column the layout allows.
        case sideColumnTooWide

        /// The problem in words.
        public var description: String {
            switch self {
            case .contrast(let failure): "\(failure)"
            case .glassOnContent(let role): "\(role) is on the content layer but drawn on Liquid Glass"
            case .clearGlassOffMedia(let role): "\(role) is drawn on clear glass but isn't over media"
            case .sideColumnTooWide: "the layout's side column leaves the main column too narrow at a regular width"
            }
        }
    }

    /// Checks the theme against what the kit's views rely on, as it's drawn with `overrides` over its own
    /// ``Components``, and returns what it breaks: nothing for every built-in family, in any brand's colours.
    ///
    /// Run it in an app's tests on every theme the app makes, above all one with palettes made by hand or with
    /// component overrides, and once more with the overrides each part of the app passes to `componentTokens(_:_:)`,
    /// which aren't part of the theme:
    ///
    /// ```swift
    /// @Test func themeReads() {
    ///     #expect(AppTheme.make().verify().isEmpty)
    /// }
    ///
    /// @Test func filterBarReads() {
    ///     // The chip tokens the app passes to componentTokens(\.chip, _:) around its filter bar.
    ///     let filterBarChips = ChipTokens(shape: .roundedRectangle, selectedTone: .success)
    ///     #expect(AppTheme.make().verify(overrides: Theme.Components(chip: filterBarChips)).isEmpty)
    /// }
    /// ```
    ///
    /// It checks, in every appearance, increased contrast included:
    ///
    /// - every pair of the palette's colours, as ``Palette/contrastFailures(in:)`` does;
    /// - every ``SurfaceRole``, at rest, selected, focused, in each tone, and carrying a destructive or a disabled
    ///   control's label: what it carries reads on what it draws, at the theme's text contrast (a disabled label at
    ///   3:1);
    /// - the components' tokens (``Components``), the theme's with `overrides` over them, the same way, such as a
    ///   chip's own material and selected tone;
    /// - that no role on the content layer, and no component on it, is drawn on Liquid Glass, and that clear glass is
    ///   only over media;
    /// - that the ``Layout``'s side column, with its margins and gutter at the theme's density, leaves the main column
    ///   at least the narrowest column wide at the narrowest regular width.
    ///
    /// The rest is complete by construction, so there's nothing to check: every surface role has a material, an edge
    /// and a shape, every ``Motion`` kind has an animation in every ``MotionStyle``, and Reduce Motion, Reduce
    /// Transparency and Increase Contrast apply to every theme. Glass draws its content in its own colours, which the
    /// kit measures for every tone; what's behind a surface the theme doesn't fill is checked as the palette's
    /// neutral surfaces. Pure value code: it writes nothing to the log.
    ///
    /// A theme's parts left out of its initialiser are the glass family's, so a theme that changes only its palette
    /// or its corners still draws every role as glass does.
    ///
    /// - Parameter overrides: The component tokens of a part of the app, over the theme's own, as
    ///   `componentTokens(_:_:)` sets them there; none by default, which checks the theme alone.
    public func verify(overrides: Components = Components()) -> [Problem] {
        var theme = self
        theme.components = components.overridden(by: overrides)
        return theme.problems()
    }

    /// What this theme breaks, with its own components.
    private func problems() -> [Problem] {
        var problems = contrastFailures().map(Problem.contrast)
        problems += SurfaceRole.allCases.flatMap { materialProblems(surfaces[$0], role: $0) }
        if let chip = components.chip.material {
            problems += materialProblems(chip, role: .chip)
        }
        if !layout.scaled(for: density).sideColumnFits {
            problems.append(.sideColumnTooWide)
        }
        for appearance in Appearance.allCases {
            for check in surfaceChecks() {
                problems += check.problems(in: self, appearance: appearance)
            }
        }
        return problems
    }

    /// The glass problems of drawing `role` on `material`.
    private func materialProblems(_ material: SurfaceMaterial, role: SurfaceRole) -> [Problem] {
        guard case .glass(let glass) = material else { return [] }
        var problems: [Problem] = []
        if !role.isFloating {
            problems.append(.glassOnContent(role))
        }
        if glass.isClear, role != .overlayOnMedia {
            problems.append(.clearGlassOffMedia(role))
        }
        return problems
    }

    /// The surfaces whose content ``verify(overrides:)`` measures: each role in each state, then each overridden
    /// component's.
    private func surfaceChecks() -> [SurfaceCheck] {
        let roles = SurfaceRole.allCases.flatMap { role in
            [
                SurfaceCheck(name: "\(role)", request: SurfaceRequest(role: role)),
                SurfaceCheck(name: "\(role).selected", request: SurfaceRequest(role: role, isSelected: true)),
                SurfaceCheck(name: "\(role).focused", request: SurfaceRequest(role: role, isFocused: true)),
                SurfaceCheck(
                    name: "\(role).destructive",
                    request: SurfaceRequest(role: role, isInteractive: true, content: .destructive)
                ),
                SurfaceCheck(
                    name: "\(role).disabled",
                    request: SurfaceRequest(role: role, isInteractive: true, content: .disabled)
                )
            ] + Tone.allCases.map { SurfaceCheck(name: "\(role).\($0)", request: SurfaceRequest(role: role, tint: $0)) }
        }
        let chip = components.chip
        guard chip != ChipTokens() else { return roles }
        let chips = [
            SurfaceCheck(name: "chipTokens", request: chip.request(isSelected: false)),
            SurfaceCheck(name: "chipTokens.selected", request: chip.request(isSelected: true))
        ] + Tone.allCases.map {
            SurfaceCheck(name: "chipTokens.\($0)", request: chip.request(isSelected: false, tone: $0))
        }
        return roles + chips
    }
}

/// One surface ``Theme/verify(overrides:)`` measures: what it asks for, and the name its failures carry.
private struct SurfaceCheck {
    let name: String
    let request: SurfaceRequest

    /// Where the content of the surface reads with less contrast than it needs in `theme` and `appearance`: at the
    /// theme's text contrast there, or 3:1 for a disabled label, which WCAG exempts from text contrast but which must
    /// still show. Glass and system materials keep the content's own colours, so they're left out.
    func problems(in theme: Theme, appearance: Appearance) -> [Theme.Problem] {
        let look = SurfaceLook(request, in: theme, appearance: appearance)
        guard look.liquidGlass == nil, case .palette(let content) = look.foreground else { return [] }
        let palette = theme.palette(for: appearance)
        let backgrounds: [(String, SRGBColor)] = switch look.fill {
        case .color(let fill)?: [("fill", fill)]
        case .material?: []
        case nil: [
                ("background", palette.background),
                ("groupedBackground", palette.groupedBackground),
                ("surface", palette.surface),
                ("secondarySurface", palette.secondarySurface),
                ("fill", palette.fill)
            ]
        }
        let requirement: ContrastRequirement = request.content == .disabled
            ? .nonText
            : theme.textContrast(in: appearance)
        return backgrounds.compactMap { backgroundName, background in
            let ratio = content.contrastRatio(with: background)
            guard !requirement.isMet(by: ratio) else { return nil }
            return .contrast(ContrastFailure(
                foregroundRole: "\(name).content",
                backgroundRole: "\(name).\(backgroundName)",
                foreground: content,
                background: background,
                ratio: ratio,
                requirement: requirement,
                appearance: appearance
            ))
        }
    }
}
