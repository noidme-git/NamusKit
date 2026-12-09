extension Theme {
    /// Liquid Glass on the floating layer (bars, floating controls, menus, controls over media) and solid content,
    /// as Apple's guidelines ask, with Apple's usual corners: the kit's default look, in the system's colours.
    public static let glass = Theme.glass(brand: .standard)

    /// The glass family in `brand`'s colours and type.
    public static func glass(brand: Brand) -> Theme {
        Theme(brand: brand)
    }

    /// Opaque surfaces everywhere, no blur and no shadows, with small radii: dense catalogues and lists, and older
    /// devices. In the system's colours.
    public static let solid = Theme.solid(brand: .standard)

    /// The solid family in `brand`'s colours and type.
    public static func solid(brand: Brand) -> Theme {
        Theme(brand: brand, surfaces: .solid, corners: .sharp)
    }

    /// Opaque surfaces raised by role: cards on soft shadows, bars, sheets and menus higher, and lighter tones in
    /// the dark. Product grids and summaries. In the system's colours.
    public static let elevated = Theme.elevated(brand: .standard)

    /// The elevated family in `brand`'s colours and type.
    public static func elevated(brand: Brand) -> Theme {
        Theme(brand: brand, surfaces: .elevated, elevation: .raised)
    }

    /// No fills on content, thin edges around cards, fields and chips, more space and calm motion: editorial pages
    /// and long profiles. In the system's colours.
    public static let outlined = Theme.outlined(brand: .standard)

    /// The outlined family in `brand`'s colours and type.
    public static func outlined(brand: Brand) -> Theme {
        Theme(
            brand: brand,
            surfaces: .outlined,
            corners: .sharp,
            borders: .outlined,
            density: .comfortable,
            motion: .calm
        )
    }

    /// Media first: the glass family's surfaces, with clear glass only on controls over photos and video, and large
    /// radii and lively motion. It suits full-bleed screens such as card stacks and galleries. In the system's
    /// colours.
    ///
    /// Controls over the app's own content stay on regular glass, whose label follows what's behind it: clear glass
    /// keeps its label white, which reads only over media dark enough for its dimming.
    public static let immersive = Theme.immersive(brand: .standard)

    /// The immersive family in `brand`'s colours and type.
    public static func immersive(brand: Brand) -> Theme {
        Theme(brand: brand, surfaces: .glass, corners: .round, motion: .expressive)
    }

    /// No blur or transparency, text at the enhanced 7:1 contrast in every appearance, thick edges on everything
    /// people act on, separators a point thick, more space and no decorative motion. In the system's colours.
    ///
    /// An app can choose it for everyone; the system's Increase Contrast setting pulls every other family towards
    /// it.
    public static let highContrast = Theme.highContrast(brand: .standard)

    /// The high-contrast family in `brand`'s colours and type: every appearance takes the palette the brand
    /// generates for Increase Contrast.
    public static func highContrast(brand: Brand) -> Theme {
        Theme(
            typography: brand.typography,
            surfaces: .highContrast,
            borders: .highContrast,
            density: .comfortable,
            motion: .reduced
        ) { appearance in
            let increased = Appearance(colorScheme: appearance.colorScheme, contrast: .increased)
            return PaletteGenerator.palette(for: brand, in: increased)
        }
    }
}
