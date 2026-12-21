import SwiftUI

extension View {
    /// Shows that the app is working on this button's action, such as finding where the person is: while `isLoading`,
    /// a spinner takes the place of the label's leading symbol and the button takes no taps.
    ///
    /// ```swift
    /// Button { locate() } label: {
    ///     Label("Use my current location", systemImage: "location")
    /// }
    /// .buttonStyle(.secondary)
    /// .buttonLoading(isLocating)
    /// ```
    ///
    /// It works with the kit's button styles, ``PrimaryButtonStyle``, ``SecondaryButtonStyle`` and
    /// ``FloatingButtonStyle``. A `Label`'s words stay where they were, beside the spinner, and keep their size; a
    /// label without a symbol, such as words alone, waits behind the spinner, which keeps its room. The button keeps
    /// its width and its look, as one people can tap, so nothing around it moves; a button that's disabled as well
    /// shows as loading. While loading, a `Label` shows its title and symbol side by side, as a button's label does,
    /// whatever label style is set: give an icon-only button an `Image`, which the spinner replaces whole.
    ///
    /// VoiceOver reads the button by its own label, as before, with "In progress" as its value while it loads, and
    /// hears "In progress" once as loading starts; it isn't announced again while it lasts, nor as it ends. The
    /// spinner moves as the system's does. It writes nothing to the log: the button's action writes what it does.
    ///
    /// - Made of: the system's spinner, in the label's colour on the solid styles.
    /// - Used by: an app's buttons whose action takes a moment, such as finding the current location.
    public func buttonLoading(_ isLoading: Bool) -> some View {
        modifier(ButtonLoadingModifier(isLoading: isLoading))
    }
}

/// What VoiceOver hears of a button while it loads.
enum ButtonLoadingLook {
    /// "In progress" as the button's value while it loads, its label its own; nothing while it doesn't.
    static func accessibility(isLoading: Bool) -> ViewAccessibility {
        ViewAccessibility(value: isLoading ? InProgressAnnouncement.value : nil)
    }
}

extension EnvironmentValues {
    /// Whether the button here is waiting on the app, as `buttonLoading(_:)` says: the kit's button styles draw its
    /// spinner.
    @Entry var isButtonLoading = false
}

/// Disables the button while it loads, tells the kit's styles to draw it loading, gives VoiceOver "In progress" as its
/// value, and announces it once as loading starts.
private struct ButtonLoadingModifier: ViewModifier {
    let isLoading: Bool

    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer

    func body(content: Content) -> some View {
        content
            .disabled(isLoading)
            .environment(\.isButtonLoading, isLoading)
            .viewAccessibility(ButtonLoadingLook.accessibility(isLoading: isLoading))
            .onChange(of: isLoading) { _, isLoading in
                guard isLoading else { return }
                InProgressAnnouncement.announce(in: locale, through: announcer)
            }
    }
}

/// A kit button's label, as `buttonLoading(_:)` asks: as it is while idle; while loading, a `Label`'s symbol gives way
/// to a spinner and its words stay, and any other label waits behind a spinner, keeping its room.
struct ButtonBusyLabel<Content: View>: View {
    let content: Content
    /// The spinner's colour: the label's, or the system's where it's nil.
    let spinnerTint: Color?

    @Environment(\.isButtonLoading) private var isLoading

    var body: some View {
        if isLoading {
            // Laid out unseen, to keep the label's room and to learn whether it has a symbol, then drawn over itself:
            // the label with its symbol's spinner, or the spinner alone.
            content
                .labelStyle(ButtonBusyLabelStyle())
                .opacity(0)
                .accessibilityHidden(true)
                .overlayPreferenceValue(ButtonBusySymbolKey.self) { hasSymbol in
                    if hasSymbol {
                        content.labelStyle(ButtonBusyLabelStyle())
                    } else {
                        ButtonSpinner()
                    }
                }
                .tint(spinnerTint)
        } else {
            content
        }
    }
}

/// A `Label` in a loading button: its title and, in its symbol's place and room, a spinner.
private struct ButtonBusyLabelStyle: LabelStyle {
    func makeBody(configuration: Configuration) -> some View {
        Label {
            configuration.title
        } icon: {
            configuration.icon
                .opacity(0)
                .overlay { ButtonSpinner() }
        }
        .labelStyle(.titleAndIcon)
        .preference(key: ButtonBusySymbolKey.self, value: true)
    }
}

/// Whether a loading button's label is a `Label`, whose symbol the spinner takes the place of.
private struct ButtonBusySymbolKey: PreferenceKey {
    static let defaultValue = false

    static func reduce(value: inout Bool, nextValue: () -> Bool) {
        value = value || nextValue()
    }
}

/// The system's spinner at the small control size, which fits a symbol's room; VoiceOver hears the button's value
/// instead.
private struct ButtonSpinner: View {
    var body: some View {
        ProgressView()
            .controlSize(.small)
            .accessibilityHidden(true)
    }
}
