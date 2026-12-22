import NamusKitCore
import SwiftUI

/// A toggle drawn as a checkbox beside its label: consent to one purpose, agreeing to terms, "select all". It looks
/// and works the same on iOS and macOS, unlike SwiftUI's own checkbox style, which is macOS-only.
///
/// The mark is a ``SelectionMark`` for several choices: an empty box in the palette's outline colour while off, and a
/// box with a check in it in the accent while on, so on and off differ by shape as well as colour. The label sits
/// beside it in the theme's body type and wraps over as many lines as it needs; at accessibility text sizes the mark
/// sits above the label instead, as the system's own toggles stack. The label's words meet the row's top and bottom,
/// so it keeps room above and below them for the marks Devanagari, Tamil and Telugu draw past a line's box, as
/// ``TextMarkRoom`` keeps; stacked, they meet its sides too, so there the mark and the label start that room in from
/// the row's edges, still lined up. A tap anywhere on the row turns it over, over at least ``HitArea/minimumSize``;
/// each tap plays the theme's selection haptic, and a change the app makes plays none. Each change moves in the
/// theme's quick motion, or fades where motion is reduced. Disabled, as `.disabled(true)` makes it, the mark and the
/// label take the kit's disabled colour.
///
/// ```swift
/// @State private var sharesLocation = false
///
/// Toggle(isOn: $sharesLocation) {
///     Text("Share my location with my trusted contacts")
/// }
/// .toggleStyle(.selectionMark)
/// ```
///
/// Over several values, as `Toggle(sources:isOn:)` makes "Select all" over a list, it's mixed while some of them are
/// on and some off: the mark shows a dash in its filled box, VoiceOver reads "Mixed" as its value, its log's change
/// says so, and a tap turns them all on.
///
/// VoiceOver reads it as one toggle, by its label, and as selected while it's on; Voice Control and Full Keyboard
/// Access know it by its label too. The whole row is one control, as the system's consent toggles are, so a link
/// inside the label doesn't open on its own: put a link to the terms beside the toggle, where it's an element of its
/// own and opens with a tap or with VoiceOver.
///
/// Start a consent toggle off, and give one purpose per toggle, so each is a clear choice the person makes. Don't use
/// it for a setting that acts at once, such as turning a feature on: that's a switch.
///
/// It writes to the log under "ui.selection-mark-toggle": each tap at info, and each change of its value, by a person
/// or by the app, at debug. Never its label.
///
/// - Made of: a ``SelectionMark`` of the checkbox kind beside the toggle's label, with ``TextMarkRoom`` above and
///   below it, in a button over the whole row.
/// - Used by: ``SignInTemplate``'s consent, ``StoredBalanceRow``,
///   ``BundlePicker``'s rows, and an app's consent rows, one purpose each, agreeing to terms, and "select
///   all" over a list.
public struct SelectionMarkToggleStyle: ToggleStyle {
    /// Creates the style.
    public init() {}

    /// Draws the toggle.
    public func makeBody(configuration: Configuration) -> some View {
        SelectionMarkToggle(configuration: configuration)
    }
}

extension ToggleStyle where Self == SelectionMarkToggleStyle {
    /// A toggle drawn as a checkbox beside its label, such as consent or agreeing to terms.
    public static var selectionMark: SelectionMarkToggleStyle {
        SelectionMarkToggleStyle()
    }
}

/// A checkbox toggle's mark and label, its haptic, and what it writes to the log.
struct SelectionMarkToggle: View {
    let configuration: ToggleStyleConfiguration

    /// The category its entries carry; a constant, read from anywhere.
    nonisolated static let category = "ui.selection-mark-toggle"

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log
    /// How many times a person turned it, which plays the haptic: a change the app makes, such as "Select all" turning
    /// mixed as a person ticks one of its rows, plays none.
    @State private var turns = 0

    var body: some View {
        let isOn = configuration.isOn
        let isEnabled = isEnabled
        let selection = SelectionMarkToggleLook.selection(isOn: isOn, isMixed: configuration.isMixed)
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.xSmall
        )
        Button {
            turnOver()
        } label: {
            layout {
                SelectionMark(selection, style: .multiple)
                configuration.label
                    .textLook(TextLook(.body, coloring: .inherited))
                    .foregroundStyle(SelectionMarkToggleLook.labelColor(isEnabled: isEnabled, in: theme.palette))
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom(.vertical)
            }
            // Stacked, the label's words meet the row's sides: the mark moves in with them, so the two line up.
            .textMarkRoom(theme.stacksContent ? .horizontal : [])
            .contentShape(Rectangle())
        }
        .buttonStyle(MarkButtonStyle())
        .viewAccessibility(
            SelectionMarkToggleLook.accessibility(isOn: isOn, isMixed: configuration.isMixed)
        ) { (_: SelectionMarkToggleLook.Action) in
            // A disabled toggle never turns over, however it's asked.
            if isEnabled {
                turnOver()
            }
        }
        .haptic(.selection, trigger: turns)
        .onChange(of: selection) { _, selection in
            ToggleEvents(log: log, category: Self.category)
                .changed(isOn: selection == .selected, isMixed: selection == .mixed)
        }
    }

    /// Turns the toggle over as a person asked, by a tap or an assistive technology's activation: the haptic plays and
    /// the tap is written.
    private func turnOver() {
        turns += 1
        ToggleEvents(log: log, category: Self.category).toggle(configuration.$isOn)
    }
}

/// What a checkbox toggle draws besides its mark, and what assistive technologies get from it.
enum SelectionMarkToggleLook {
    /// The colour of the label: the palette's primary text colour, or the kit's disabled colour while disabled, both
    /// of which read on every surface.
    static func labelColor<Value>(isEnabled: Bool, in palette: Palette<Value>) -> Value {
        isEnabled ? palette.primaryText : SurfaceContent.disabled.text(in: palette)
    }

    /// What VoiceOver hears of the toggle: its own label, which Voice Control and Full Keyboard Access know it by too,
    /// as a toggle, selected while it's on, and "Mixed" while it stands for several values some of which are on
    /// (`isMixed`). Its row, the button's label, takes taps over the minimum area as every kit button's label does
    /// (``ButtonChromeLook/labelAccessibility``). Activating it, as VoiceOver's double tap, Voice Control's "Tap" and
    /// Full Keyboard Access do, runs ``Action/toggle``, a tap's own, so it's written alike and does nothing while the
    /// toggle is disabled.
    static func accessibility(isOn: Bool, isMixed: Bool = false) -> ViewAccessibility {
        var accessibility = ViewAccessibility.toggle(isOn: isOn, isMixed: isMixed)
        accessibility.activation = ViewAccessibility.ActionValue(Action.toggle)
        return accessibility
    }

    /// What activating a checkbox toggle asks for.
    enum Action: Hashable, Sendable {
        /// Turn it over, as a tap does.
        case toggle
    }

    /// The mark of a toggle whose value is `isOn`: mixed while it stands for several values some of which are on, as
    /// SwiftUI's `isMixed` says, whose `isOn` is then false; else selected while it's on.
    static func selection(isOn: Bool, isMixed: Bool) -> SelectionMark.Selection {
        isMixed ? .mixed : SelectionMark.Selection(isSelected: isOn)
    }
}

#Preview("Selection mark toggle") {
    ThemesPreview {
        VStack(alignment: .leading) {
            Toggle(isOn: .constant(false)) { Text(verbatim: "Share my location with my trusted contacts") }
            Toggle(isOn: .constant(true)) { Text(verbatim: "Select all") }
            Toggle(sources: [Binding.constant(true), .constant(false)], isOn: \.self) { Text(verbatim: "Select all") }
            Toggle(isOn: .constant(false)) { Text(verbatim: "Email me offers") }
                .disabled(true)
        }
        .toggleStyle(.selectionMark)
        .frame(width: 220)
    }
}
