import NamusKitCore
import SwiftUI

/// A toggle drawn as a symbol alone, filled while it's on: save to a wishlist, shortlist, bookmark, favourite.
///
/// Off, the symbol is its outline in the palette's icon colour; on, it's filled in its tone's text colour, so on and
/// off differ by shape as well as colour, and both show on every surface. Each tap bounces the symbol, unless the
/// theme's motion is reduced or Reduce Motion is on, and plays the theme's selection haptic; a change the app makes,
/// such as a saved item it loads, does neither. Disabled, as `.disabled(true)` makes it, it takes the kit's disabled
/// colour. Pressed, it dims, and it takes taps over at least ``HitArea/minimumSize``.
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
/// reports it as a toggle, and as selected while it's on. Activating it, as VoiceOver's double tap, Voice Control's
/// "Tap" and Full Keyboard Access do, turns it as a tap does. Give a symbol with a filled form, such as "heart", "star"
/// or "bookmark".
///
/// It writes to the log under "ui.symbol-toggle": each tap at info, and each change of its value, by a person or by
/// the app, at debug. Never its label or its symbol.
///
/// Don't use it for an action that isn't on or off, such as Share: that's an ``IconButton``.
///
/// - Made of: a `Button` labelled by an ``Icon``, filled while on, with the theme's selection haptic.
/// - Used by: ``AnswerCard``'s heart,
///   ``ProductCard``'s heart, ``RequestActionBar``'s save toggle, and an app's wishlists, bookmarks and
///   shortlists.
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

/// A toggle's symbol, the bounce and haptic of a person's turn, and what it writes to the log.
struct SymbolToggle: View {
    let configuration: ToggleStyleConfiguration
    let systemImage: String
    let tone: Tone

    /// The category its entries carry; a constant, read from anywhere.
    nonisolated static let category = "ui.symbol-toggle"

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    /// How many times a person turned it, by a tap or an activation: what bounces the symbol and plays the haptic, so
    /// a change the app makes, such as a saved item it loads, does neither.
    @State private var turns = 0

    var body: some View {
        let isOn = configuration.isOn
        let isEnabled = isEnabled
        let coloring = SymbolToggleLook.coloring(isOn: isOn, isEnabled: isEnabled, tone: tone)
        Button {
            turnOver()
        } label: {
            Icon(systemImage: systemImage, coloring: coloring, textStyle: .body)
                .symbolVariant(SymbolToggleLook.variant(isOn: isOn))
                .symbolEffect(.bounce, value: turns)
                .symbolEffectsRemoved(theme.motion.fadesTransitions)
                .imageScale(.large)
                .foregroundStyle(SymbolToggleLook.disabledColor(in: theme.palette))
        }
        .buttonStyle(MarkButtonStyle())
        .viewAccessibility(
            SymbolToggleLook.accessibility(isOn: isOn),
            configurationLabel: configuration.label
        ) { (_: SymbolToggleLook.Action) in
            // A disabled toggle never turns over, however it's asked.
            if isEnabled {
                turnOver()
            }
        }
        .haptic(.selection, trigger: turns)
        .onChange(of: isOn) { _, isOn in
            ToggleEvents(log: log, category: Self.category).changed(isOn: isOn)
        }
    }

    /// Turns the toggle over as a person asked, by a tap or an assistive technology's activation: the symbol bounces,
    /// the haptic plays and the tap is written.
    private func turnOver() {
        turns += 1
        ToggleEvents(log: log, category: Self.category).toggle(configuration.$isOn)
    }
}

/// How a symbol toggle is coloured: the icon's colouring while it's enabled, and the kit's disabled colour, which the
/// toggle gives what's around the icon, while it isn't; and what VoiceOver hears of it.
enum SymbolToggleLook {
    /// What VoiceOver hears of the toggle: the label it was given, which doesn't show, as a toggle, selected while it's
    /// on. Voice Control answers to the same label. Activating it, as VoiceOver's double tap, Voice Control's "Tap" and
    /// Full Keyboard Access do, runs ``Action/toggle``, a tap's own, so it bounces, plays and is written alike, and
    /// does nothing while the toggle is disabled.
    static func accessibility(isOn: Bool) -> ViewAccessibility {
        var accessibility = ViewAccessibility.toggle(isOn: isOn, label: .configuration)
        accessibility.activation = ViewAccessibility.ActionValue(Action.toggle)
        return accessibility
    }

    /// What activating a symbol toggle asks for.
    enum Action: Hashable, Sendable {
        /// Turn it over, as a tap does.
        case toggle
    }

    /// The symbol's form: filled while on and its outline while off, so the two differ by shape as well as colour.
    static func variant(isOn: Bool) -> SymbolVariants {
        isOn ? .fill : .none
    }

    /// The symbol's colouring: the tone's while on, the colour for marks while off, each of which shows on every
    /// surface; while disabled, what's around it, which is ``disabledColor(in:)``.
    static func coloring(isOn: Bool, isEnabled: Bool, tone: Tone) -> Icon.Coloring {
        guard isEnabled else { return .inherited }
        return isOn ? .tone(tone) : .neutral
    }

    /// The colour of a disabled toggle's symbol: the kit's disabled colour, which shows on every surface.
    static func disabledColor<Value>(in palette: Palette<Value>) -> Value {
        SurfaceContent.disabled.text(in: palette)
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
