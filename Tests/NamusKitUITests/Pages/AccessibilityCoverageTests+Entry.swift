import SwiftUI
@testable import NamusKitUI

extension AccessibilityCoverageTests {
    /// What VoiceOver gets from one of the entry molecules' samples.
    static func entryReading(of sample: EntrySample) -> Reading {
        switch sample {
        case .searchField, .searchFieldWithText, .searchFieldSubmitting:
            .element(SearchFieldLook.fieldAccessibility)
        case .searchSuggestionRow:
            suggestion("Red running shoes", kind: .suggestion)
        case .searchSuggestionRowRecent:
            suggestion("Red sandals", kind: .recent)
        case .searchSuggestionRowCategory:
            suggestion("Footwear", kind: .category)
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
