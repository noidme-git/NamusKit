import SwiftUI

/// Values that change how copyable texts look: the text style of their words, the symbols of their copy button, and
/// the tone it takes once copied. ``CopyableText`` draws with them.
///
/// Every value is optional: nil keeps the theme's own, worked out where the text is drawn.
///
/// ```swift
/// OrderSummary()
///     .componentTokens(\.copyableText, CopyableTextTokens(textStyle: .title3))
/// ```
///
/// Colours are tones, never colours, so the theme's checks cover them (``Theme/verify(overrides:)``).
public struct CopyableTextTokens: Sendable, Hashable {
    /// The text style the words are sized by, in the theme's monospaced type. Nil: the body style.
    public var textStyle: Font.TextStyle?
    /// The SF Symbol of the copy button. Nil: two sheets, "doc.on.doc".
    public var copySymbol: String?
    /// The SF Symbol the button shows once it has copied. Nil: a checkmark, "checkmark".
    public var copiedSymbol: String?
    /// The tone the button takes once it has copied. Nil: success.
    public var copiedTone: Tone?

    /// Creates copyable text tokens; each value left out keeps the theme's.
    ///
    /// - Parameters:
    ///   - textStyle: The text style the words are sized by.
    ///   - copySymbol: The SF Symbol of the copy button.
    ///   - copiedSymbol: The SF Symbol the button shows once it has copied.
    ///   - copiedTone: The tone the button takes once it has copied.
    public init(
        textStyle: Font.TextStyle? = nil,
        copySymbol: String? = nil,
        copiedSymbol: String? = nil,
        copiedTone: Tone? = nil
    ) {
        self.textStyle = textStyle
        self.copySymbol = copySymbol
        self.copiedSymbol = copiedSymbol
        self.copiedTone = copiedTone
    }

    /// These tokens with each value `overrides` sets in place of this one.
    func overridden(by overrides: CopyableTextTokens) -> CopyableTextTokens {
        CopyableTextTokens(
            textStyle: overrides.textStyle ?? textStyle,
            copySymbol: overrides.copySymbol ?? copySymbol,
            copiedSymbol: overrides.copiedSymbol ?? copiedSymbol,
            copiedTone: overrides.copiedTone ?? copiedTone
        )
    }
}
