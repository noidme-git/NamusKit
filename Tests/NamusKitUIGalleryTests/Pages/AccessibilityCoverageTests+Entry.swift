import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from a sample of the search field's accessories, its button form or its prompts.
    static func searchFieldFormReading(of sample: EntrySample) -> Reading {
        switch sample {
        case .searchFieldPrompts:
            // The text field reads the first prompt; the prompts drawn over it are skipped.
            .element(SearchFieldLook.fieldAccessibility)
        case .searchFieldAccessoryUnavailable:
            .element(DisabledReasonLook.accessibility(EntrySampleView.microphoneReason))
        case .searchFieldButton:
            .control(
                name: SearchFieldLook.buttonAccessibility(prompt: Text(verbatim: "Search brands")),
                target: ButtonChromeLook.labelAccessibility
            )
        default:
            .control(
                name: IconButton(Text(verbatim: "Search by voice"), systemImage: "mic") {}.accessibility,
                target: ButtonChromeLook.labelAccessibility
            )
        }
    }

    /// What VoiceOver gets from one of the entry samples.
    static func entryReading(of sample: EntrySample) -> Reading { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .searchField, .searchFieldWithText, .searchFieldSubmitting:
            .element(SearchFieldLook.fieldAccessibility)
        case .searchFieldAccessories, .searchFieldAccessoryUnavailable, .searchFieldButton, .searchFieldPrompts:
            searchFieldFormReading(of: sample)
        case .searchSuggestionRow:
            suggestion("Red running shoes", kind: .suggestion)
        case .searchSuggestionRowRecent:
            suggestion("Red sandals", kind: .recent)
        case .searchSuggestionRowCategory:
            suggestion("Footwear", kind: .category)
        case .searchSuggestionRowScope, .searchSuggestionRowPhoto:
            .control(
                name: SearchSuggestionRowLook.accessibility(
                    text: "Red running shoes",
                    kind: .suggestion,
                    scope: EntrySampleView.scope
                ),
                target: ButtonChromeLook.labelAccessibility
            )
        case .codeField:
            code(typed: 0, length: 6)
        case .codeFieldTyped:
            code(typed: 4, length: 6)
        case .codeFieldInvalid:
            code(typed: 6, length: 6)
        case .codeFieldAlphanumeric:
            code(typed: 2, length: 4)
        case .copyableText:
            .element(CopyableTextLook.accessibility(text: "SAVE10", label: nil))
        case .copyableTextLabelled:
            .element(CopyableTextLook.accessibility(text: "ORD-4821-9930", label: Text(verbatim: "Order ID")))
        case .couponField, .couponFieldRejected:
            // A checked field: the field, then Apply, which reads its title.
            .element(CheckedFieldLook.actionAccessibility(isChecking: false))
        case .couponFieldApplied:
            .element(CouponFieldLook.appliedAccessibility(code: "SAVE10", label: nil))
        case .numberPad:
            .element(NumberPadLook.dotsAccessibility(count: 2, length: 6))
        case .numberPadLocked:
            .element(NumberPadLook.lockoutAccessibility)
        case .findBar:
            // The field, where it stands as one element, "Result 2 of 12", then the up and down buttons.
            .element(FindBarLook.positionAccessibility(FindBarLook.Position(current: 1, total: 12, hasWords: true)))
        case .findBarNoResults:
            .element(FindBarLook.positionAccessibility(FindBarLook.Position(current: 0, total: 0, hasWords: true)))
        case .completionList:
            // The field, then the list as a group whose escape closes it, each row a button.
            .element(CompletionListLook.accessibility)
        case .voiceSearchOverlay:
            // A group of its parts, whose escape closes it: Close, the transcript, Stop.
            .element(VoiceSearchOverlayLook.accessibility)
        }
    }

    /// A suggestion row's button, named by `text` with its `kind` as its value.
    private static func suggestion(_ text: String, kind: SearchSuggestionRow.Kind) -> Reading {
        .control(
            name: SearchSuggestionRowLook.accessibility(text: text, kind: kind),
            target: ButtonChromeLook.labelAccessibility
        )
    }

    /// A code field's text field, with `typed` characters of `length`.
    private static func code(typed: Int, length: Int) -> Reading {
        .element(CodeFieldLook.accessibility(
            label: nil,
            typedCount: typed,
            length: length,
            locale: Locale(identifier: "en_IN")
        ))
    }
}
