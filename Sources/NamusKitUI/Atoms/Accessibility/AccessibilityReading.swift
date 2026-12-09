import SwiftUI

/// What VoiceOver reads for one of the kit's views: its label, its value and its traits, or nothing, when it's hidden
/// because the view around it speaks for it.
///
/// The one seam between a view and VoiceOver, as a view's events are between it and the log: a view works out its
/// reading as a plain value from what it's given, and applies it with `accessibilityReading(_:)`, so the tests check
/// what VoiceOver hears without a screen reader.
///
/// ```swift
/// static func reading(for status: DeliveryStatus) -> AccessibilityReading {
///     AccessibilityReading(label: .kit(status.spokenName))
/// }
///
/// var body: some View {
///     mark.accessibilityReading(Self.reading(for: status))
/// }
/// ```
struct AccessibilityReading: Equatable {
    /// Words VoiceOver reads, kept as what they're made of, so a test can read them in any language.
    enum Words: Equatable {
        /// The kit's own words, from its String Catalog, with any values in them written in the reader's locale.
        case kit(LocalizedStringResource)
        /// Words the app gave, read as they are.
        case given(Text)
        /// Characters read one at a time, such as a code's digits.
        case characters(String)
        /// A length of time, written in `style` in the reader's locale, such as "4 minutes, 32 seconds".
        case duration(Duration, Duration.UnitsFormatStyle)
        /// A date, written in `style` in the reader's locale, such as "Friday, 4 December 2026 at 2:05 PM".
        case date(Date, Date.FormatStyle)
        /// A date written relative to the anchor of `style`, such as "2 hr. ago".
        case relativeDate(Date, Date.AnchoredRelativeFormatStyle)

        /// The words as a `Text`, in `locale`: the kit's words looked up in its String Catalog for that locale.
        func text(in locale: Locale) -> Text {
            switch self {
            case .kit(var resource):
                resource.locale = locale
                return Text(resource)
            case .given(let text):
                return text
            case .characters(let characters):
                return Text(verbatim: characters).speechSpellsOutCharacters()
            case .duration(let duration, let style):
                return Text(duration, format: style)
            case .date(let date, let style):
                return Text(date, format: style)
            case .relativeDate(let date, let style):
                return Text(date, format: style)
            }
        }
    }

    /// What VoiceOver calls the view; nil for no label of its own.
    var label: Words?
    /// What VoiceOver reads after the label, such as a value that changes; nil for none.
    var value: Words?
    /// What kind of element it is, such as one whose value updates often.
    var traits: AccessibilityTraits = []
    /// Whether VoiceOver skips the view, because the view around it says what it means.
    var isHidden = false
    /// Whether a long press at the largest text sizes shows the view large, for a view that doesn't grow with the
    /// text, as a tab bar's items don't.
    var showsLargeContentViewer = false

    /// A view VoiceOver skips: a decoration, or a part of a view that speaks for it.
    static let hidden = AccessibilityReading(isHidden: true)
}

extension View {
    /// Makes this view one element that VoiceOver reads as `reading` says, or hides it.
    func accessibilityReading(_ reading: AccessibilityReading) -> some View {
        modifier(AccessibilityReadingModifier(reading: reading))
    }
}

/// Applies a reading: one element, its label, value and traits, or hidden. The large content viewer is a choice a
/// view makes once, not a state, so the branch it takes never changes for a view.
private struct AccessibilityReadingModifier: ViewModifier {
    let reading: AccessibilityReading

    @Environment(\.locale) private var locale

    func body(content: Content) -> some View {
        let element = content
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(reading.label?.text(in: locale) ?? Text(verbatim: ""))
            .accessibilityValue(reading.value?.text(in: locale) ?? Text(verbatim: ""))
            .accessibilityAddTraits(reading.traits)
            .accessibilityHidden(reading.isHidden)
        if reading.showsLargeContentViewer {
            element.accessibilityShowsLargeContentViewer()
        } else {
            element
        }
    }
}
