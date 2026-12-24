import NamusKitCore
import SwiftUI

/// A phone number with its country calling code: the code, with its flag, as a button before the number, which asks
/// the screen to show a list of codes to choose from; or, for an app that serves one country, a fixed code beside the
/// number that isn't a button.
///
/// ```swift
/// PhoneField(code: form.callingCode, number: $form.number, isValid: form.numberIsValid) {
///     isChoosingCode = true
/// }
///
/// PhoneField(code: home, number: $form.number, onChooseCode: nil)
/// ```
///
/// The field keeps to itself: choosing a code is the screen's, which shows its list in a sheet and passes the code
/// chosen back, so the field stays one input. A fixed code, with no `onChooseCode`, is drawn as words beside the
/// digits that aren't typed, in the form field's affix look, with no chevron. The number is typed on the phone pad
/// and filled in from the person's own card where they allow it. While `isValid` is `false`, the field's edge is
/// danger, and, with Differentiate Without Color, an exclamation mark follows the number; say why near it, as with any
/// field. It's drawn as the kit's other fields are, on the theme's ``SurfaceRole/field`` surface, with an accent edge
/// while it has focus, the code button in a ``TextButtonStyle`` in the tone from the ``PhoneFieldTokens``.
///
/// VoiceOver reads the code button as "Country Code", its value the region's name and the code, such as "India, +91",
/// and the number as "Phone number"; Voice Control answers to both names, and the code button takes taps over at least
/// ``HitArea/minimumSize`` and shows the theme's focus ring. A fixed code is skipped where it's drawn and read before
/// the number's name, "India, +91, Phone number", so every stop on the number, Full Keyboard Access's too, says it.
///
/// The code and the number read left to right in every language, so a right-to-left layout shows "+91" and the
/// number's groups in order, the code still on the leading side. At accessibility text sizes the code goes above the
/// number, so the number keeps the field's width.
///
/// It writes to the log under "ui.phone-field": at info each tap on the code button; at debug as it gains and loses
/// focus and as it turns valid again; at warning as it turns, or shows up, invalid. Never the number or the code.
///
/// Don't check the number inside the view: pass the app's own check as `isValid`. Don't use it for a one-time code
/// sent by text: that's a code field.
///
/// - Made of: a button in ``TextButtonStyle`` with the code and an ``Icon``, or, for a fixed code, the form field's
///   affix words, a text field, and `fieldSurface(isFocused:isInvalid:)`, writing under its own category.
/// - Used by: ``AddressForm``'s phone number, and an app's sign-in, sign-up and contact forms.
public struct PhoneField: View {
    private let code: CallingCode
    private let number: Binding<String>
    private let isValid: Bool
    private let onChooseCode: (() -> Void)?

    /// Creates a phone number field.
    ///
    /// - Parameters:
    ///   - code: The calling code chosen, or the one the app dials.
    ///   - number: The number typed, without the code.
    ///   - isValid: Whether the app's own check accepts the number; `true` by default.
    ///   - onChooseCode: What a tap on the code does: show the list of codes. Nil for a fixed code, for an app that
    ///     serves one country: the code shows beside the number, not as a button.
    public init(
        code: CallingCode,
        number: Binding<String>,
        isValid: Bool = true,
        onChooseCode: (() -> Void)?
    ) {
        self.code = code
        self.number = number
        self.isValid = isValid
        self.onChooseCode = onChooseCode
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.layoutDirection) private var layoutDirection
    @EnvironmentLog private var log
    @FocusState private var isFocused: Bool

    /// The field.
    public var body: some View {
        let tokens = theme.components.phoneField
        let spacing = tokens.spacing(in: theme)
        // At accessibility sizes the code goes above the number, so the number keeps the row's width to be typed in. A
        // fixed code sits on the digits' baseline, as the words beside a field's digits do.
        let layout = theme.sideBySideLayout(
            alignment: onChooseCode == nil ? .firstTextBaseline : .center,
            spacing: spacing,
            stackedSpacing: theme.spacing.xSmall
        )
        layout {
            if let onChooseCode {
                Button {
                    PhoneFieldLook.chooseCode(onChooseCode, events: PhoneFieldEvents(log: log))
                } label: {
                    HStack(spacing: theme.spacing.xxSmall) {
                        if let flag = code.flag {
                            Text(verbatim: flag)
                        }
                        Text(verbatim: code.shown(in: locale))
                        Icon(systemImage: PhoneFieldLook.chooseSymbol, coloring: .inherited, textStyle: .caption)
                    }
                }
                .buttonStyle(TextButtonStyle(tone: tokens.resolvedTone))
                .viewAccessibility(PhoneFieldLook.codeAccessibility(code))
            } else {
                FieldAffix(PhoneFieldLook.fixedCode(code, in: locale))
            }
            TextField(text: number) {
                Text(PhoneFieldLook.phoneNumber)
            }
            .phoneNumberEntry()
            .multilineTextAlignment(PhoneFieldLook.numberAlignment(in: layoutDirection))
            .environment(\.layoutDirection, .leftToRight)
            .focused($isFocused)
            .viewAccessibility(
                onChooseCode == nil
                    ? PhoneFieldLook.numberAccessibility(fixedCode: code)
                    : PhoneFieldLook.numberAccessibility
            )
        }
        .fieldSurface(isFocused: isFocused, isInvalid: !isValid, category: PhoneFieldEvents.category)
    }
}

extension View {
    /// Takes a phone number: the phone pad where there is one, and the person's own number offered from their card.
    fileprivate func phoneNumberEntry() -> some View {
        #if os(iOS)
        keyboardType(.phonePad).textContentType(.telephoneNumber)
        #else
        textContentType(.telephoneNumber)
        #endif
    }
}

/// A phone number field's words and symbols, what VoiceOver hears of it, and what a tap on its code does.
enum PhoneFieldLook {
    /// The symbol after the code, saying it opens a list.
    static let chooseSymbol = "chevron.down"

    /// Where the typed number sits in its input, which always reads left to right so its groups of digits keep
    /// their order: against the code, on the left in a left-to-right `layoutDirection` and the right in a
    /// right-to-left one.
    static func numberAlignment(in layoutDirection: LayoutDirection) -> TextAlignment {
        layoutDirection == .rightToLeft ? .trailing : .leading
    }

    /// "Country Code": the code button's name.
    static var countryCode: LocalizedStringResource {
        LocalizedStringResource(
            "Country Code",
            bundle: #bundle,
            comment: """
                The spoken name of the button before a phone number \
                that shows the country's calling code, such as +91.
                """
        )
    }

    /// "Phone number": the number's name.
    static var phoneNumber: LocalizedStringResource {
        LocalizedStringResource(
            "Phone number",
            bundle: #bundle,
            comment: "The name of the field where a person types their phone number, after the country calling code."
        )
    }

    /// What VoiceOver hears of the code button: "Country Code", then the region and the code, such as "India, +91";
    /// Voice Control answers to "Country Code".
    static func codeAccessibility(_ code: CallingCode) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(countryCode)),
            value: .formatted(code, format: CallingCodeSpokenStyle()),
            inputLabels: [.kit(countryCode)]
        )
    }

    /// What VoiceOver hears of the number: the field as the system reads it, named "Phone number", which Voice Control
    /// answers to.
    static let numberAccessibility = ViewAccessibility(inputLabels: [.kit(phoneNumber)])

    /// What VoiceOver hears of the number after a fixed `code`, which is skipped where it's drawn: the region and the
    /// code, then the field's own name, "India, +91, Phone number", at every stop on it; Voice Control answers to
    /// "Phone number".
    static func numberAccessibility(fixedCode code: CallingCode) -> ViewAccessibility {
        ViewAccessibility(
            label: .wordsThenOwn(.formatted(code, format: CallingCodeSpokenStyle())),
            inputLabels: [.kit(phoneNumber)]
        )
    }

    /// A fixed `code` as it's drawn beside the number in `locale`: the region's flag, where it has one, then the code
    /// inside its left-to-right isolate, as one run of words.
    static func fixedCode(_ code: CallingCode, in locale: Locale) -> Text {
        Text(verbatim: [code.flag, code.shown(in: locale)].compactMap(\.self).joined(separator: " "))
    }

    /// What a tap on the code does: writes it to `events`, then runs `onChooseCode`.
    static func chooseCode(_ onChooseCode: () -> Void, events: PhoneFieldEvents) {
        events.codeTapped()
        onChooseCode()
    }
}

/// What a phone number field writes to the log, under "ui.phone-field": a tap on its code, and, through
/// ``FieldEvents``, its focus and validity. Never the number or the code.
struct PhoneFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.phone-field"

    /// Events written to `log`, under the phone number field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person tapped the code, to choose another.
    func codeTapped() {
        log.info("codeTapped")
    }
}

#Preview("Phone field") {
    ThemesPreview {
        VStack {
            PhoneField(code: CallingCode(region: Locale.Region("IN"), number: 91), number: .constant("")) {}
            PhoneField(
                code: CallingCode(region: Locale.Region("IN"), number: 91),
                number: .constant(""),
                onChooseCode: nil
            )
            PhoneField(
                code: CallingCode(region: Locale.Region("IN"), number: 91),
                number: .constant("98765"),
                isValid: false
            ) {}
        }
        .frame(width: 300)
    }
}
