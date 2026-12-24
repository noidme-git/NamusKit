import NamusKitUI
import SwiftUI

/// The samples of the components an app's settings are made of: the theme picker, following the system, dark in high
/// contrast, and showing a shop's surfaces in place of conversations' bubbles.
enum SettingSample: String, CaseIterable {
    case themePicker
    case themePickerDark
    case themePickerSurfaces
}

/// One of the settings samples, drawn with the theme above it.
struct SettingSampleView: View {
    let sample: SettingSample

    private static let width: CGFloat = 340

    var body: some View {
        switch sample {
        case .themePicker:
            ThemePicker(selection: .constant(.glass), appearance: .constant(.system))
                .frame(width: Self.width)
        case .themePickerDark:
            ThemePicker(selection: .constant(.highContrast), appearance: .constant(.dark))
                .frame(width: Self.width)
        case .themePickerSurfaces:
            ThemePicker(
                families: [.solid, .outlined, .elevated],
                surfaces: [.card, .field, .chip],
                selection: .constant(.solid),
                appearance: .constant(.system)
            )
            .frame(width: Self.width)
        }
    }
}
