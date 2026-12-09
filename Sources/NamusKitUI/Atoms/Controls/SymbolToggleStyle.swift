import NamusKitCore
import SwiftUI

/// A toggle drawn as a symbol alone, filled while it's on: save to a wishlist, shortlist, bookmark, favourite.
///
/// Off, the symbol is its outline in the palette's icon colour; on, it's filled in its tone's text colour, so on and
/// off differ by shape as well as colour, and both show on every surface. Each change bounces the symbol, unless the
/// theme's motion is reduced or Reduce Motion is on, and plays the theme's selection haptic. Disabled, as
/// `.disabled(true)` makes it, it takes the kit's disabled colour. Pressed, it dims, and it takes taps over at least
/// ``HitArea/minimumSize``.
///
/// ```swift
/// Toggle("Save to Wishlist", isOn: $isSaved)
///     .toggleStyle(.symbol("heart", tone: .danger))
///
/// Toggle("Shortlist", isOn: $isShortlisted)
///     .toggleStyle(.symbol("star"))
/// ```
///
/// The toggle's label doesn't show, but VoiceOver reads it, so give one that says what the toggle does; VoiceOver
/// reports it as a toggle, and as selected while it's on. Give a symbol with a filled form, such as "heart", "star" or
/// "bookmark".
///
/// It writes to the log under "ui.symbol-toggle": each tap at info, and each change of its value, by a person or by
/// the app, at debug. Never its label or its symbol.
public struct SymbolToggleStyle: ToggleStyle {
    private let systemImage: String
    private let tone: Tone

    /// Creates the style.
    ///
    /// - Parameters:
    ///   - systemImage: The SF Symbol, in its outline form, such as "heart"; it's filled while the toggle is on.
    ///   - tone: The colour of the symbol while it's on: the accent by default.
    public init(_ systemImage: String, tone: Tone = .accent) {
        self.systemImage = systemImage
        self.tone = tone
    }

    /// Draws the toggle.
    public func makeBody(configuration: Configuration) -> some View {
        SymbolToggle(configuration: configuration, systemImage: systemImage, tone: tone)
    }
}

extension ToggleStyle where Self == SymbolToggleStyle {
    /// A toggle drawn as the SF Symbol `systemImage`, filled in `tone` while it's on, such as a wishlist's heart.
    public static func symbol(_ systemImage: String, tone: Tone = .accent) -> SymbolToggleStyle {
        SymbolToggleStyle(systemImage, tone: tone)
    }
}

/// A toggle's symbol, its bounce and haptic, and what it writes to the log.
struct SymbolToggle: View {
    let configuration: ToggleStyleConfiguration
    let systemImage: String
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log

    var body: some View {
        let isOn = configuration.isOn
        let color = SymbolToggleLook.color(isOn: isOn, isEnabled: isEnabled, tone: tone, in: theme.palette)
        Button {
            Self.toggle(configuration.$isOn, events: SymbolToggleEvents(log: log))
        } label: {
            Label {
                configuration.label
            } icon: {
                Image(systemName: systemImage)
                    .symbolVariant(isOn ? .fill : .none)
                    .foregroundStyle(color)
                    .symbolEffect(.bounce, value: isOn)
                    .symbolEffectsRemoved(theme.motion.fadesTransitions)
            }
            .labelStyle(.iconOnly)
            .font(theme.typography.font(.body))
            .imageScale(.large)
        }
        .buttonStyle(MarkButtonStyle())
        .accessibilityAddTraits(isOn ? [.isToggle, .isSelected] : .isToggle)
        .haptic(.selection, trigger: isOn)
        .onChange(of: isOn) { _, isOn in
            SymbolToggleEvents(log: log).changed(isOn: isOn)
        }
    }

    /// What a tap does: writes it to `events`, then turns `isOn` over.
    static func toggle(_ isOn: Binding<Bool>, events: SymbolToggleEvents) {
        events.toggled(isOn: !isOn.wrappedValue)
        isOn.wrappedValue.toggle()
    }
}

/// The colour of a symbol toggle, from any palette: the view reads it from a `Palette<Color>`, and the tests check it
/// on a `Palette<SRGBColor>`.
enum SymbolToggleLook {
    /// The symbol's colour: the tone's text colour while on, the icon colour while off, and the kit's disabled colour
    /// while disabled, each of which shows on every surface.
    static func color<Value>(isOn: Bool, isEnabled: Bool, tone: Tone, in palette: Palette<Value>) -> Value {
        guard isEnabled else { return SurfaceContent.disabled.text(in: palette) }
        return isOn ? palette[tone].text : palette.icon
    }
}

/// What a symbol toggle writes to the log, under "ui.symbol-toggle": a tap, through
/// ``SymbolToggle/toggle(_:events:)``, and each change of its value.
struct SymbolToggleEvents {
    private let log: Log

    /// Events written to `log`, under the symbol toggle's category.
    init(log: Log) {
        self.log = log.component(.symbolToggle)
    }

    /// A person tapped the toggle, turning it on or off.
    func toggled(isOn: Bool) {
        log.info("toggled isOn=\(isOn)")
    }

    /// The toggle's value changed, by a person or by the app.
    func changed(isOn: Bool) {
        log.debug("changed isOn=\(isOn)")
    }
}

#Preview("Symbol toggle") {
    ThemesPreview {
        Toggle(isOn: .constant(true)) { Text(verbatim: "Save to Wishlist") }
            .toggleStyle(.symbol("heart", tone: .danger))
        Toggle(isOn: .constant(false)) { Text(verbatim: "Save to Wishlist") }
            .toggleStyle(.symbol("heart", tone: .danger))
        Toggle(isOn: .constant(true)) { Text(verbatim: "Shortlist") }
            .toggleStyle(.symbol("star"))
        Toggle(isOn: .constant(false)) { Text(verbatim: "Bookmark") }
            .toggleStyle(.symbol("bookmark"))
            .disabled(true)
    }
}
