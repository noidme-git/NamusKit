import SwiftUI

/// Draws a button or link in a template's row as the row itself, and tells the template before its own action runs.
///
/// A primitive style, so it sees every way a button runs: a tap, VoiceOver, Voice Control, a keyboard. It hands the
/// press to ``TemplateRowChrome``, which draws the row. Given to every button in the app's sections as they're read
/// (``TemplateSectionList``), since SwiftUI ignores a style given to a row once read.
struct TemplateRowButtonStyle: PrimitiveButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TemplateRowButton(configuration: configuration)
    }
}

/// A row's button: the app's, run through the ``TemplateRowTap`` it hands up to its row, then its own action.
private struct TemplateRowButton: View {
    let configuration: PrimitiveButtonStyleConfiguration

    @State private var tap = TemplateRowTap()

    var body: some View {
        Button(role: configuration.role) {
            TemplateSectionsLook.run(tapped: { tap.tapped?() }, action: configuration.trigger)
        } label: {
            configuration.label
        }
        .buttonStyle(TemplateRowChrome())
        .preference(key: TemplateRowTaps.self, value: [TemplateRowTaps.Handle(tap: tap)])
    }
}

/// What a button in a template's row calls as it runs, set by the row it's in: the way the row's place reaches the
/// button. The template can hand the app's views nothing down, as SwiftUI draws them in the environment where the
/// sections were read; so each button hands one of these up, as ``TemplateRowTaps``, and its row fills it in.
@MainActor
package final class TemplateRowTap {
    /// What the button calls before its own action: the row's report of its place, or nil, which reports nothing,
    /// until the row sets it, in a header or a footer, and where the template reports no taps.
    package var tapped: (@MainActor () -> Void)?
}

/// The taps the buttons in a part of the view hand up, inner views first: how a row finds its buttons.
package struct TemplateRowTaps: PreferenceKey {
    /// A button's tap, the same while the button is shown.
    package struct Handle: Equatable {
        package let tap: TemplateRowTap

        package static func == (lhs: Handle, rhs: Handle) -> Bool {
            lhs.tap === rhs.tap
        }
    }

    package static var defaultValue: [Handle] {
        []
    }

    package static func reduce(value: inout [Handle], nextValue: () -> [Handle]) {
        value += nextValue()
    }
}

/// A row's button as the row: the label at the row's full width and least height, taking taps all over, in the
/// borderless colours every kit button shares, the theme's focus ring round it, and a dimmed press that doesn't
/// settle.
private struct TemplateRowChrome: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        TemplateRowChromeBody(configuration: configuration)
    }
}

private struct TemplateRowChromeBody: View {
    let configuration: ButtonStyleConfiguration

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @Environment(\.isFocused) private var isFocused

    var body: some View {
        let tone = ButtonColors.tone(.accent, role: configuration.role)
        let colors = ButtonColors.colors(.borderless, tone: tone, isEnabled: isEnabled, in: theme.palette)
        configuration.label
            .foregroundStyle(colors.label)
            .frame(maxWidth: .infinity, minHeight: theme.density.minimumRowHeight, alignment: .leading)
            .contentShape(Rectangle())
            .focusRing(isFocused: isFocused, in: SurfaceShape.rectangle)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .pressResponse(isPressed: configuration.isPressed, settles: false)
    }
}
