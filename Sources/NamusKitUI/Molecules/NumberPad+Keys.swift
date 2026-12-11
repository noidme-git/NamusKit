import SwiftUI

/// A number pad's keys: 1 to 9 in three rows, then biometrics or a space, 0, and delete.
struct NumberPadKeys: View {
    let spacing: CGFloat
    let canBiometrics: Bool
    let biometry: NumberPad.Biometry
    let press: (NumberPadKey) -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let tokens = theme.components.numberPad
        let size = tokens.keyControlSize ?? .extraLarge
        let side = theme.sizes.ringDiameter(size)
        let showsLetters = tokens.showsLetters ?? true
        Grid(horizontalSpacing: spacing, verticalSpacing: spacing) {
            ForEach(NumberPadLook.digitRows, id: \.self) { row in
                GridRow {
                    ForEach(row, id: \.self) { digit in
                        digitKey(digit, side: side, controlSize: size, showsLetters: showsLetters)
                    }
                }
            }
            GridRow {
                Group {
                    if canBiometrics {
                        IconButton(
                            Text(NumberPadLook.biometricsWords(biometry)),
                            systemImage: NumberPadLook.biometricsSymbol(biometry)
                        ) {
                            press(.biometrics)
                        }
                    } else {
                        Color.clear
                    }
                }
                .frame(width: side, height: side)
                digitKey(0, side: side, controlSize: size, showsLetters: showsLetters)
                IconButton(Text(NumberPadLook.deleteWords), systemImage: NumberPadLook.deleteSymbol) {
                    press(.delete)
                }
                .frame(width: side, height: side)
            }
        }
        .controlSize(size)
        // Keys run as a phone's keypad does, 1 at the top left, in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The key for `digit`: the digit in the locale's digits, with its letters under it, in a round key `side` points
    /// across.
    private func digitKey(_ digit: Int, side: CGFloat, controlSize: ControlSize, showsLetters: Bool) -> some View {
        let padding = theme.sizes.controlPadding(controlSize).vertical
        return Button {
            press(.digit(digit))
        } label: {
            VStack(spacing: 0) {
                Text(digit, format: .number)
                    .textLook(TextLook(.display, textStyle: .title2, usesMonospacedDigits: true, coloring: .inherited))
                if showsLetters, let letters = NumberPadLook.letters(digit) {
                    Text(verbatim: letters)
                        .textLook(TextLook(.caption, textStyle: .caption2, coloring: .inherited))
                        .viewAccessibility(.hidden)
                }
            }
            .dynamicTypeSize(...NumberPadLook.largestKeyTextSize)
            .frame(width: max(side - 2 * padding, 0), height: max(side - 2 * padding, 0))
        }
        .buttonStyle(SecondaryButtonStyle(shape: .circle))
        .viewAccessibility(NumberPadLook.keyAccessibility(digit))
    }
}
