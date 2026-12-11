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
        let showsLetters = tokens.showsLetters ?? true
        NumberPadKeyGrid(preferredSide: theme.sizes.ringDiameter(size), spacing: spacing) {
            ForEach(NumberPadLook.rowDigits, id: \.self) { digit in
                digitKey(digit, controlSize: size, showsLetters: showsLetters)
            }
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            digitKey(0, controlSize: size, showsLetters: showsLetters)
            IconButton(Text(NumberPadLook.deleteWords), systemImage: NumberPadLook.deleteSymbol) {
                press(.delete)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .controlSize(size)
        // Keys run as a phone's keypad does, 1 at the top left, in every language.
        .environment(\.layoutDirection, .leftToRight)
    }

    /// The key for `digit`: the digit in the locale's digits, with its letters under it, in a round key as large as
    /// the grid makes it.
    private func digitKey(_ digit: Int, controlSize: ControlSize, showsLetters: Bool) -> some View {
        Button {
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
            // The key's round chrome pads this, so the key fills the square the grid gives it.
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .buttonStyle(SecondaryButtonStyle(shape: .circle))
        .viewAccessibility(NumberPadLook.keyAccessibility(digit))
    }
}

/// Lays a number pad's twelve keys out as a phone's keypad does, four rows of three, left to right: each key a square
/// as large as the theme asks, or smaller where the space offered can't hold them, so the pad fits a narrow phone in
/// every theme and density; never below ``HitArea/minimumSize``.
struct NumberPadKeyGrid: Layout {
    /// The side the theme asks for each key.
    let preferredSide: CGFloat
    /// The space between keys, across and down.
    let spacing: CGFloat

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let side = NumberPadLook.keySide(
            preferred: preferredSide,
            spacing: spacing,
            width: proposal.width,
            height: proposal.height
        )
        return NumberPadLook.gridSize(side: side, spacing: spacing)
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let side = NumberPadLook.keySide(
            preferred: preferredSide,
            spacing: spacing,
            width: bounds.width,
            height: bounds.height
        )
        let keyProposal = ProposedViewSize(width: side, height: side)
        for (index, key) in subviews.enumerated() {
            let column = CGFloat(index % NumberPadLook.columns)
            let row = CGFloat(index / NumberPadLook.columns)
            key.place(
                at: CGPoint(x: bounds.minX + column * (side + spacing), y: bounds.minY + row * (side + spacing)),
                anchor: .topLeading,
                proposal: keyProposal
            )
        }
    }
}

extension NumberPadLook {
    /// How many keys a row holds.
    static let columns = 3
    /// How many rows of keys there are: three of digits, then biometrics, 0 and delete.
    static let rows = 4

    /// The side of each key, `preferred` points as the theme asks, or less where `width` or `height` can't hold four
    /// rows of three with `spacing` between; never below ``HitArea/minimumSize``. A nil length is no limit.
    static func keySide(preferred: CGFloat, spacing: CGFloat, width: CGFloat?, height: CGFloat?) -> CGFloat {
        var side = preferred
        if let width, width.isFinite {
            side = min(side, (width - CGFloat(columns - 1) * spacing) / CGFloat(columns))
        }
        if let height, height.isFinite {
            side = min(side, (height - CGFloat(rows - 1) * spacing) / CGFloat(rows))
        }
        return max(side, HitArea.minimumSize)
    }

    /// The size four rows of three keys `side` points across take, with `spacing` between.
    static func gridSize(side: CGFloat, spacing: CGFloat) -> CGSize {
        CGSize(
            width: CGFloat(columns) * side + CGFloat(columns - 1) * spacing,
            height: CGFloat(rows) * side + CGFloat(rows - 1) * spacing
        )
    }

    /// The letters a phone's keypad gives `digit`, "ABC" for 2; nil for 0 and 1, which have none.
    static func letters(_ digit: Int) -> String? {
        switch digit {
        case 2: "ABC"
        case 3: "DEF"
        case 4: "GHI"
        case 5: "JKL"
        case 6: "MNO"
        case 7: "PQRS"
        case 8: "TUV"
        case 9: "WXYZ"
        default: nil
        }
    }
}
