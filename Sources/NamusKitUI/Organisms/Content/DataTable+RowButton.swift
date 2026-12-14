import SwiftUI

/// The button on each part of a row people can tap: it tells the table while it's pressed, so the table dims every
/// part of the row as one, and draws the theme's focus ring round its part, where its part takes focus, and takes
/// taps over at least ``HitArea/minimumSize``, as ``MarkButtonStyle`` does. It doesn't dim its part itself: the table
/// does.
struct DataTableRowButtonStyle: ButtonStyle {
    /// The row's index.
    let row: Int
    /// The row the table dims as pressed.
    let pressedRow: Binding<Int?>

    func makeBody(configuration: Configuration) -> some View {
        DataTableRowButtonChrome(configuration: configuration, row: row, pressedRow: pressedRow)
    }
}

/// A row's button's part, its focus ring, and its press, told to the table.
struct DataTableRowButtonChrome: View {
    let configuration: ButtonStyleConfiguration
    let row: Int
    let pressedRow: Binding<Int?>

    @Environment(\.isFocused) private var isFocused

    var body: some View {
        configuration.label
            .focusRing(isFocused: isFocused, in: SurfaceShape.rectangle)
            .viewAccessibility(ButtonChromeLook.labelAccessibility)
            .onChange(of: configuration.isPressed) { _, isPressed in
                pressedRow.wrappedValue = DataTableLook.pressedRow(
                    after: pressedRow.wrappedValue,
                    row: row,
                    isPressed: isPressed
                )
            }
    }
}
