import NamusKitCore
import SwiftUI

/// Lets people choose how the app looks: one of the built-in theme families the app offers, each shown as a sample
/// drawn in that family, and light, dark or the system's appearance.
///
/// ```swift
/// @AppStorage("themeFamily") private var family = Theme.Family.glass
/// @AppStorage("appearance") private var appearance = ThemePicker.AppearanceMode.system
///
/// ThemePicker(families: [.glass, .solid, .highContrast], brand: brand, selection: $family, appearance: $appearance)
///
/// // At the root of the scene:
/// content
///     .theme(family.theme(brand: brand))
///     .preferredColorScheme(appearance.colorScheme)
/// ```
///
/// Each family's sample is drawn in that family, in the app's brand: a card and an outgoing and an incoming bubble on
/// the family's background, each with a little text, so people see its surfaces, corners, edges and density before
/// they choose. Under each, a selection mark and the family's name; the chosen family's mark is filled, so the choice
/// never shows by colour alone. The samples sit in a row that scrolls sideways, or, at the accessibility text sizes, in
/// one column, so none is out of sight; the appearance is a segmented picker above them. The picker only changes the
/// two bindings: the app applies them, as above.
///
/// - States: each family chosen or not; each appearance chosen.
/// - Interactions: a tap on a sample chooses its family; the segmented picker chooses the appearance.
///
/// VoiceOver reads the samples as a "Theme" group of buttons, each by its family's name, "Glass", and "Selected" for
/// the chosen one; the sample's text is left out. Voice Control answers to each family's name. The appearance reads as
/// the system's segmented picker does. Each sample shows the theme's focus ring and takes taps over at least
/// ``HitArea/minimumSize``. It writes to the log under "ui.theme-picker", at info, each family and each appearance a
/// person chooses, by its name; a sample drawn in its family writes nothing, as it changes no setting.
///
/// Don't use it to change one colour: that's the app's brand. Don't offer a family the app hasn't checked in its tests
/// with ``Theme/verify(overrides:)``.
///
/// - Made of: a sample of each family's background, card and bubble surfaces with text, the bubbles in
///   ``BubbleShape``, a ``SelectionMark`` and the family's name, and a segmented `Picker`, from
///   ``ThemePickerTokens``.
/// - Used by: an app's appearance settings.
public struct ThemePicker: View {
    /// Whether the app is light, dark or follows the system.
    public enum AppearanceMode: String, Sendable, Hashable, CaseIterable {
        /// As the system's appearance is set.
        case system
        /// Always light.
        case light
        /// Always dark.
        case dark

        /// The colour scheme to prefer, with `preferredColorScheme(_:)`: nil to follow the system.
        public var colorScheme: ColorScheme? {
            switch self {
            case .system: nil
            case .light: .light
            case .dark: .dark
            }
        }
    }

    private let families: [Theme.Family]
    private let brand: Brand
    private let selection: Binding<Theme.Family>
    private let appearance: Binding<AppearanceMode>

    /// Creates a theme picker.
    ///
    /// - Parameters:
    ///   - families: The families people may choose from, in the order shown, each once, where it first comes; every
    ///     built-in family by default.
    ///   - brand: The app's brand, which each sample is drawn in; the system's colours by default.
    ///   - selection: The chosen family.
    ///   - appearance: Whether the app is light, dark or follows the system.
    public init(
        families: [Theme.Family] = Theme.Family.allCases,
        brand: Brand = .standard,
        selection: Binding<Theme.Family>,
        appearance: Binding<AppearanceMode>
    ) {
        self.families = families.uniqued()
        self.brand = brand
        self.selection = selection
        self.appearance = appearance
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var samples = ThemeSamples()

    /// The appearance picker over a row of the families' samples.
    public var body: some View {
        let tokens = theme.components.themePicker
        let events = ThemePickerEvents(log: log)
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            Picker(selection: ThemePickerLook.appearanceBinding(appearance, events: events)) {
                ForEach(AppearanceMode.allCases, id: \.self) { mode in
                    Text(ThemePickerLook.name(of: mode)).tag(mode)
                }
            } label: {
                Text(ThemePickerLook.appearanceName)
            }
            .pickerStyle(.segmented)
            // The system's segments draw a Devanagari vowel sign a little past their leading edge.
            .textMarkRoom(.horizontal)
            if theme.stacksContent {
                VStack(alignment: .leading, spacing: tokens.spacing(in: theme)) {
                    choices(tokens: tokens, events: events)
                }
                .viewAccessibility(ThemePickerLook.familiesAccessibility)
            } else {
                ScrollView(.horizontal) {
                    HStack(alignment: .top, spacing: tokens.spacing(in: theme)) {
                        choices(tokens: tokens, events: events)
                    }
                    .padding(.vertical, theme.spacing.xxSmall)
                }
                .scrollIndicators(.hidden)
                .viewAccessibility(ThemePickerLook.familiesAccessibility)
            }
        }
    }

    /// A button for each family, its sample drawn in the family's theme, built once for the brand.
    private func choices(tokens: ThemePickerTokens, events: ThemePickerEvents) -> some View {
        ForEach(families, id: \.self) { family in
            Button {
                ThemePickerLook.choose(family, selection: selection, events: events)
            } label: {
                ThemeChoice(
                    family: family,
                    sampled: samples.theme(of: family, brand: brand),
                    isSelected: family == selection.wrappedValue,
                    padding: tokens.samplePadding(in: theme)
                )
            }
            .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
            .viewAccessibility(
                ThemePickerLook.choiceAccessibility(family, isSelected: family == selection.wrappedValue)
            )
        }
    }
}

/// One family's choice: its sample drawn in the family's theme, `sampled`, then its selection mark and name in the
/// picker's own theme.
private struct ThemeChoice: View {
    let family: Theme.Family
    let sampled: Theme
    let isSelected: Bool
    let padding: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xSmall) {
            ThemeSample(padding: padding)
                .sampledTheme(sampled)
            HStack(spacing: theme.spacing.xxSmall) {
                SelectionMark(isSelected: isSelected)
                Text(ThemePickerLook.name(of: family))
                    .textRole(.tag)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .textMarkRoom(.vertical)
        .contentShape(.rect)
    }
}

/// What one family looks like, drawn in that family: its background, with a card and an outgoing and an incoming
/// bubble, each with a little text, the bubbles in the family's own bubble shape.
private struct ThemeSample: View {
    let padding: CGFloat

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let outgoing = BubbleShape(side: .trailing, run: .alone, in: theme)
        let incoming = BubbleShape(side: .leading, run: .alone, in: theme)
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            Text(verbatim: ThemePickerLook.sampleText)
                .textRole(.headline)
                .padding(padding)
                .frame(maxWidth: .infinity, alignment: .leading)
                .surface(.card)
            Text(verbatim: ThemePickerLook.sampleText)
                .textRole(.body)
                .padding(.horizontal, padding)
                .padding(.vertical, theme.spacing.xxSmall)
                .padding(.trailing, outgoing.tailWidth)
                .surface(.outgoingBubble, in: outgoing)
                .frame(maxWidth: .infinity, alignment: .trailing)
            Text(verbatim: ThemePickerLook.sampleText)
                .textRole(.body)
                .padding(.horizontal, padding)
                .padding(.vertical, theme.spacing.xxSmall)
                .padding(.leading, incoming.tailWidth)
                .surface(.incomingBubble, in: incoming)
        }
        .padding(padding)
        .fixedSize()
        .surface(.background, in: SurfaceShape.roundedRectangle(radius: theme.corners.medium))
    }
}

/// What a theme picker shows, what VoiceOver hears of it, and what a choice does: pure value code, which writes only
/// what its caller passes it.
enum ThemePickerLook {
    /// The text a sample's card and bubbles show: the first letters of an alphabet, as type specimens show, which no
    /// language needs translated.
    static let sampleText = "Aa"

    /// What VoiceOver hears of the row of samples: a "Theme" group whose buttons keep their own names.
    static var familiesAccessibility: ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(themeName)))
    }

    /// What VoiceOver hears of a family's button: its name alone, and "Selected" for the chosen one; Voice Control
    /// answers to the name.
    static func choiceAccessibility(_ family: Theme.Family, isSelected: Bool) -> ViewAccessibility {
        ViewAccessibility(
            element: .ignoringParts,
            label: .words(.kit(name(of: family))),
            traits: isSelected ? .isSelected : [],
            inputLabels: [.kit(name(of: family))]
        )
    }

    /// What a tap on a family's sample does: writes it, by the family's name, then chooses it.
    @MainActor
    static func choose(_ family: Theme.Family, selection: Binding<Theme.Family>, events: ThemePickerEvents) {
        events.chosen(family)
        selection.wrappedValue = family
    }

    /// The appearance picker's binding: what the person picks is written, by its name, then set on `appearance`; what
    /// the app sets is read as it is.
    static func appearanceBinding(
        _ appearance: Binding<ThemePicker.AppearanceMode>,
        events: ThemePickerEvents
    ) -> Binding<ThemePicker.AppearanceMode> {
        Binding {
            appearance.wrappedValue
        } set: { mode in
            events.appearanceChosen(mode)
            appearance.wrappedValue = mode
        }
    }

    /// "Theme": the name of the row of families' samples.
    static var themeName: LocalizedStringResource {
        LocalizedStringResource(
            "theme-picker.theme",
            defaultValue: "Theme",
            bundle: #bundle,
            comment: """
                A noun: the name of a row of samples of how an app can look, such as glass or high contrast, one of \
                which people choose in the app's appearance settings.
                """
        )
    }

    /// "Appearance": the name of the light, dark and system picker.
    static var appearanceName: LocalizedStringResource {
        LocalizedStringResource(
            "Appearance",
            bundle: #bundle,
            comment: "The name of the choice in an app's settings between a light look, a dark look and the system's."
        )
    }

    /// An appearance's name in the picker.
    static func name(of mode: ThemePicker.AppearanceMode) -> LocalizedStringResource {
        switch mode {
        case .system:
            LocalizedStringResource(
                "appearance.system",
                defaultValue: "System",
                bundle: #bundle,
                comment: "In an app's appearance settings: the app is light or dark as the phone's own setting is."
            )
        case .light:
            LocalizedStringResource(
                "appearance.light",
                defaultValue: "Light",
                bundle: #bundle,
                comment: "In an app's appearance settings: the app always has light backgrounds and dark text."
            )
        case .dark:
            LocalizedStringResource(
                "appearance.dark",
                defaultValue: "Dark",
                bundle: #bundle,
                comment: "In an app's appearance settings: the app always has dark backgrounds and light text."
            )
        }
    }

    /// A family's name, under its sample and for VoiceOver.
    static func name(of family: Theme.Family) -> LocalizedStringResource {
        switch family {
        case .glass:
            LocalizedStringResource(
                "theme-family.glass",
                defaultValue: "Glass",
                bundle: #bundle,
                comment: "The name of a look an app can have: see-through glass bars and buttons over solid content."
            )
        case .solid:
            LocalizedStringResource(
                "theme-family.solid",
                defaultValue: "Solid",
                bundle: #bundle,
                comment: "The name of a look an app can have: opaque surfaces everywhere, nothing see-through."
            )
        case .elevated:
            LocalizedStringResource(
                "theme-family.elevated",
                defaultValue: "Elevated",
                bundle: #bundle,
                comment: "The name of a look an app can have: cards and bars raised above the background by shadows."
            )
        case .outlined:
            LocalizedStringResource(
                "theme-family.outlined",
                defaultValue: "Outlined",
                bundle: #bundle,
                comment: "The name of a look an app can have: no fills behind content, thin lines round it instead."
            )
        case .immersive:
            LocalizedStringResource(
                "theme-family.immersive",
                defaultValue: "Immersive",
                bundle: #bundle,
                comment: """
                    The name of a look an app can have: photos and videos first, very round corners, lively motion.
                    """
            )
        case .highContrast:
            LocalizedStringResource(
                "theme-family.high-contrast",
                defaultValue: "High contrast",
                bundle: #bundle,
                comment: "The name of a look an app can have: strong colours, thick edges and nothing see-through."
            )
        }
    }
}

/// What a theme picker writes to the log, under "ui.theme-picker": each family and each appearance a person chooses,
/// by its name.
struct ThemePickerEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.theme-picker"

    /// Events written to `log`, under the theme picker's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose `family`.
    func chosen(_ family: Theme.Family) {
        log.info("chosen family=\(name: family)")
    }

    /// A person chose `mode`.
    func appearanceChosen(_ mode: ThemePicker.AppearanceMode) {
        log.info("appearanceChosen mode=\(name: mode)")
    }
}

#Preview("Theme picker") {
    @Previewable @State var family = Theme.Family.glass
    @Previewable @State var appearance = ThemePicker.AppearanceMode.system
    ThemesPreview {
        ThemePicker(selection: $family, appearance: $appearance)
            .frame(width: 360)
    }
}
