/// What an app chooses about its look: its colours and its type. Everything else a ``Theme`` works out from it.
///
/// A brand is a small value, cheap to store and compare. The colours are seeds: the theme keeps each one where it
/// already reads and otherwise moves only its lightness, so a well-chosen colour arrives unchanged and any other
/// still keeps its hue.
///
/// ```swift
/// let brand = Brand(accent: 0x6B4FD8, tintsSurfaces: true, typography: Typography(design: .rounded))
/// let theme = Theme(brand: brand)
/// ```
public struct Brand: Sendable, Hashable {
    /// The brand's own colour: main actions, selection, links.
    public var accent: SRGBColor
    /// The colour of success.
    public var success: SRGBColor
    /// The colour of warnings.
    public var warning: SRGBColor
    /// The colour of failures and destructive actions.
    public var danger: SRGBColor
    /// Whether backgrounds and surfaces take a faint wash of the accent's hue. When `false`, they are the system's
    /// neutral greys.
    public var tintsSurfaces: Bool
    /// The brand's type.
    public var typography: Typography

    /// Creates a brand. The status colours default to the system's green, orange and red, as iOS 26 and macOS 26 draw
    /// them in the light appearance; the theme works out their dark and increased-contrast forms.
    public init(
        accent: SRGBColor,
        success: SRGBColor = 0x34C759,
        warning: SRGBColor = 0xFF8D28,
        danger: SRGBColor = 0xFF383C,
        tintsSurfaces: Bool = false,
        typography: Typography = .standard
    ) {
        self.accent = accent
        self.success = success
        self.warning = warning
        self.danger = danger
        self.tintsSurfaces = tintsSurfaces
        self.typography = typography
    }

    /// The system's look: its blue accent and status colours as iOS 26 and macOS 26 draw them in the light
    /// appearance, neutral surfaces and the system font.
    public static let standard = Brand(accent: 0x0088FF)

    /// The seed colour of `tone`.
    subscript(tone: Tone) -> SRGBColor {
        switch tone {
        case .accent: accent
        case .success: success
        case .warning: warning
        case .danger: danger
        }
    }
}
