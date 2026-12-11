import NamusKitCore
import SwiftUI

/// A field for a one-time or verification code: a box for each character, filled as people type, paste or let the
/// keyboard fill in a code it received.
///
/// Each box is drawn as the kit's fields are, on the theme's ``SurfaceRole/field`` surface: the box the next character
/// goes in has the accent's edge and a caret while the field is focused, and every box takes danger's edge while the
/// code is invalid, with an exclamation mark where Differentiate Without Color is on. The boxes are as wide as the
/// widest character the code can hold, in Latin and in the digits of Devanagari, Tamil and Telugu, so they line up
/// whatever they hold, and they grow with Dynamic Type: where they don't fit on one row, as six boxes don't on a phone
/// at the largest text sizes, they wrap onto two or three. They run from left to right in every language, as a code's
/// characters do. The field keeps only the characters the code is made of, up to its length, so a pasted "123 456" or a
/// code with a dash fills it as "123456". Digits typed in any script, such as "१२३", are kept as the digits 0 to 9, and
/// letters as A to Z in upper case, so the app always gets a code it can check; a superscript, a Roman numeral or a
/// letter with an accent isn't kept. On iOS the keyboard offers a code that came by message, and shows digits only for
/// a code of digits. The space between the boxes comes from ``CodeFieldTokens``.
///
/// ```swift
/// CodeField(code: $code, length: 6, isInvalid: wasRejected)
///     .onChange(of: code) { _, code in
///         if code.count == 6 { verify(code) }
///     }
/// ```
///
/// VoiceOver reads it as one text field, by its label, "Code" unless the app gives another, with how much is typed as
/// its value, such as "4 of 6", never the characters; Voice Control answers to its label. When the code turns invalid,
/// VoiceOver announces "Code not accepted"; say why in words near the field.
///
/// It writes to the log under "ui.code-field": at debug how many characters are typed, of how many, as they change; at
/// info when a person pastes, or the keyboard fills in, several at once, and when the code is complete; and at warning
/// when the app marks it invalid. Never the code.
///
/// Don't use it for a password or a PIN people choose: that's a secure field. Don't check the code inside it: the app
/// checks it and sets `isInvalid`.
///
/// - Made of: a box for each character, the kit's code character box, over a `TextField` that takes the typing.
/// - Used by: an app's sign-in, phone and email verification, and pairing screens.
public struct CodeField: View {
    /// The characters a code is made of.
    public enum Characters: Sendable, Hashable, CaseIterable {
        /// Digits only, as most verification codes are, kept as 0 to 9.
        case digits
        /// Letters and digits, kept as A to Z in upper case and 0 to 9.
        case alphanumeric
    }

    private let code: Binding<String>
    private let length: Int
    private let characters: Characters
    private let isInvalid: Bool
    private let label: Text?

    /// Creates a code field.
    ///
    /// - Parameters:
    ///   - code: The code typed so far.
    ///   - length: How many characters the code has; at least one. Six by default.
    ///   - characters: The characters the code is made of; digits by default.
    ///   - isInvalid: Whether the app rejected the code; false by default.
    ///   - label: What VoiceOver and Voice Control call the field; "Code" by default.
    public init(
        code: Binding<String>,
        length: Int = 6,
        characters: Characters = .digits,
        isInvalid: Bool = false,
        label: Text? = nil
    ) {
        self.code = code
        self.length = max(length, 1)
        self.characters = characters
        self.isInvalid = isInvalid
        self.label = label
        _entry = State(initialValue: code.wrappedValue)
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool
    /// The text field's own text: what's typed, filtered back to the code at once, so the field never holds a
    /// character the boxes don't show, and Backspace always takes away the last box's.
    @State private var entry: String

    /// The code field.
    public var body: some View {
        let spacing = TokenSafety.spacing(theme.components.codeField.spacing, in: theme, standard: theme.spacing.small)
        ViewThatFits(in: .horizontal) {
            ForEach(CodeFieldLook.boxesPerRow(length: length), id: \.self) { perRow in
                boxes(perRow: perRow, spacing: spacing)
            }
        }
        // A code reads from left to right in every language, as digits do.
        .environment(\.layoutDirection, .leftToRight)
        .allowsHitTesting(false)
        .background {
            input
        }
        .onChange(of: entry) { _, typed in
            let kept = CodeFieldLook.accepted(typed, length: length, characters: characters)
            if let settled = CodeFieldLook.writeBack(typed: typed, kept: kept) {
                entry = settled
            }
            if code.wrappedValue != kept {
                code.wrappedValue = kept
            }
        }
        .onChange(of: code.wrappedValue) { previous, current in
            let events = CodeFieldEvents(log: log)
            for change in CodeFieldLook.changes(from: previous, to: current, length: length) {
                events.write(change, length: length)
            }
            // The app set the code, such as clearing it after a rejection: the field follows.
            if entry != current {
                entry = current
            }
        }
        .onChange(of: isInvalid) { _, isInvalid in
            guard isInvalid else { return }
            CodeFieldEvents(log: log).invalid()
            announcer.announce(SpokenTitle.resource(CodeFieldLook.notAcceptedWords).resolved(in: locale))
        }
    }

    /// A box for each character, `perRow` to a row, so a code too wide for the screen at a large text size wraps
    /// onto a second row rather than running off it.
    private func boxes(perRow: Int, spacing: CGFloat) -> some View {
        let typed = Array(code.wrappedValue)
        let next = CodeFieldLook.nextIndex(typedCount: typed.count, length: length)
        return VStack(alignment: .leading, spacing: spacing) {
            ForEach(CodeGroups.rows(count: length, columns: perRow), id: \.self) { row in
                HStack(spacing: spacing) {
                    ForEach(row, id: \.self) { index in
                        CodeCharacterBox(
                            character: index < typed.count ? typed[index] : nil,
                            alphabet: CodeFieldLook.alphabet(characters),
                            isFocused: isFocused && index == next,
                            isInvalid: isInvalid
                        )
                    }
                }
            }
        }
    }

    /// The text field under the boxes that takes the typing: as large as the boxes, so a tap anywhere on them focuses
    /// it, its own characters and caret clear, since the boxes show them.
    private var input: some View {
        // No prompt: the boxes show what's typed, and the label is only for VoiceOver and Voice Control.
        TextField(text: $entry, prompt: Text(verbatim: "")) {
            label ?? Text(CodeFieldLook.codeWords)
        }
        .textFieldStyle(.plain)
        .focused($isFocused)
        .foregroundStyle(.clear)
        .tint(.clear)
        .autocorrectionDisabled()
        .codeEntry(characters)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .viewAccessibility(CodeFieldLook.accessibility(
            label: label,
            typedCount: code.wrappedValue.count,
            length: length,
            locale: locale
        ))
    }
}

extension View {
    /// Asks the keyboard for a one-time code made of `characters`: digits only for a code of digits, and the code that
    /// came by message, where the platform offers one.
    @ViewBuilder
    fileprivate func codeEntry(_ characters: CodeField.Characters) -> some View {
        #if os(iOS)
        textContentType(.oneTimeCode)
            .keyboardType(characters == .digits ? .numberPad : .asciiCapable)
            .textInputAutocapitalization(.characters)
        #else
        self
        #endif
    }
}

/// What a code field keeps of what's typed, what VoiceOver hears of it, and what it writes as it changes.
enum CodeFieldLook {
    /// The alphabet of the boxes for a code of `characters`.
    static func alphabet(_ characters: CodeField.Characters) -> CodeAlphabet {
        switch characters {
        case .digits: .digits
        case .alphanumeric: .alphanumeric
        }
    }

    /// What the field keeps of `text`, up to `length`: decimal digits in any script, as 0 to 9, and for an
    /// alphanumeric code letters as A to Z in upper case. A letter that upper-cases to several, such as "ß" to "SS",
    /// keeps each of them.
    static func accepted(_ text: String, length: Int, characters: CodeField.Characters) -> String {
        var kept = ""
        for character in text {
            if let digit = asciiDigit(character) {
                kept.append(digit)
            } else if characters == .alphanumeric, character.isLetter {
                kept += String(character).uppercased().filter { $0.isASCII && $0.isLetter }
            }
        }
        return String(kept.prefix(max(length, 0)))
    }

    /// `character` as one of the digits 0 to 9, where it's a decimal digit in any script, such as "३" or a
    /// full-width "３"; nil for anything else, a superscript "²" or a Roman numeral "Ⅳ" too.
    static func asciiDigit(_ character: Character) -> Character? {
        guard character.unicodeScalars.count == 1,
              character.unicodeScalars.first?.properties.numericType == .decimal,
              let value = character.wholeNumberValue,
              (0...9).contains(value)
        else { return nil }
        return Character(String(value))
    }

    /// The text the field must show once `typed` is filtered to `kept`: `kept`, where filtering changed it, so a
    /// refused character, or a seventh digit in a full field, never stays in the field; nil where nothing was
    /// refused.
    static func writeBack(typed: String, kept: String) -> String? {
        typed == kept ? nil : kept
    }

    /// How many boxes to a row to try, most first: every box on one row, then half on each of two rows, then a third
    /// on each of three.
    static func boxesPerRow(length: Int) -> [Int] {
        let length = max(length, 1)
        var choices: [Int] = []
        for rows in 1...3 {
            let perRow = (length + rows - 1) / rows
            if !choices.contains(perRow) {
                choices.append(perRow)
            }
        }
        return choices
    }

    /// The box the next character goes in, with `typedCount` typed of `length`: the last box once the code is full.
    static func nextIndex(typedCount: Int, length: Int) -> Int {
        min(max(typedCount, 0), max(length - 1, 0))
    }

    /// What changed as the code went from `previous` to `current`, of `length` characters, in the order the log writes
    /// it: how many are typed; several added at once, by a paste or the keyboard's suggestion; and the code completed.
    static func changes(from previous: String, to current: String, length: Int) -> [Change] {
        guard previous != current else { return [] }
        var changes: [Change] = [.filled(current.count)]
        if current.count - previous.count > 1 {
            changes.append(.pasted)
        }
        if current.count >= length, previous.count < length {
            changes.append(.completed)
        }
        return changes
    }

    /// A change to a code field, as its log writes it.
    enum Change: Equatable {
        /// This many characters are typed.
        case filled(Int)
        /// Several characters arrived at once: a paste, or the keyboard filling in a code.
        case pasted
        /// Every character is typed.
        case completed
    }

    /// What VoiceOver hears of the field: a text field named by `label`, or "Code", with how much is typed of how many
    /// as its value, the length written as `locale` writes numbers, never the characters; Voice Control answers to its
    /// name.
    static func accessibility(label: Text?, typedCount: Int, length: Int, locale: Locale) -> ViewAccessibility {
        let name: ViewAccessibility.Words = label.map(ViewAccessibility.Words.given) ?? .kit(codeWords)
        return ViewAccessibility(
            label: .words(name),
            value: .kit(progressWords(typedCount, of: length, locale: locale)),
            inputLabels: [name]
        )
    }

    /// "Code": a code field's name, unless the app gives another.
    static var codeWords: LocalizedStringResource {
        LocalizedStringResource(
            "Code",
            bundle: #bundle,
            comment: "The spoken name of a field for a one-time or verification code, with a box for each character."
        )
    }

    /// "4 of 6": how many characters of a code are typed, of how many, the length written as `locale` writes numbers.
    /// The typed count alone picks the words' plural form, so the length goes in already written.
    static func progressWords(_ typedCount: Int, of length: Int, locale: Locale) -> LocalizedStringResource {
        LocalizedStringResource(
            "\(typedCount) of \(length.formatted(.number.locale(locale)))",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a code field: how many characters are typed, then how many the code has, \
                already written as a number, such as 4 of 6. The one form is for one character typed. Keep the typed \
                count first.
                """
        )
    }

    /// "Code not accepted": what VoiceOver announces when the app marks the code invalid.
    static var notAcceptedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Code not accepted",
            bundle: #bundle,
            comment: "What VoiceOver announces when the app rejects the one-time or verification code typed in a field."
        )
    }
}

/// What a code field writes to the log, under "ui.code-field": how many characters are typed, a paste, the code
/// completed, and the app marking it invalid. Never the code.
struct CodeFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.code-field"

    /// Events written to `log`, under the code field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// Writes `change` to a field of `length` characters.
    func write(_ change: CodeFieldLook.Change, length: Int) {
        switch change {
        case .filled(let count): log.debug("filled count=\(count) length=\(length)")
        case .pasted: log.info("pasted")
        case .completed: log.info("completed")
        }
    }

    /// The app marked the code invalid.
    func invalid() {
        log.warning("invalid")
    }
}

#Preview("Code field") {
    ThemesPreview {
        CodeField(code: .constant(""))
        CodeField(code: .constant("4821"))
        CodeField(code: .constant("482193"), isInvalid: true)
        CodeField(code: .constant("A7"), length: 4, characters: .alphanumeric)
    }
}
