import SwiftUI

/// The samples of the molecules an app's settings are made of: the theme picker, following the system, and dark in
/// high contrast.
enum SettingSample: String, CaseIterable {
    case themePicker
    case themePickerDark
}

/// One of the settings molecules' samples, drawn with the theme above it.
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
        }
    }
}
