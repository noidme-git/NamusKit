import SwiftUI

/// The samples of the molecules people type or copy into: the search field, the suggestion rows under it, the code
/// field and the copyable text.
enum EntrySample: String, CaseIterable {
    case searchField
    case searchFieldWithText
    case searchFieldSubmitting
    case searchSuggestionRow
    case searchSuggestionRowRecent
    case searchSuggestionRowCategory
    case codeField
    case codeFieldTyped
    case codeFieldInvalid
    case codeFieldAlphanumeric
    case copyableText
    case copyableTextLabelled
}

/// One of the entry molecules' samples, drawn with the theme above it.
struct EntrySampleView: View {
    let sample: EntrySample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let prompt = "Search brands"
    private static let query = "Red shoes"
    private static let suggestion = "Red running shoes"
    private static let recent = "Red sandals"
    private static let categorySuggestion = "Footwear"
    private static let coupon = "SAVE10"
    private static let reference = "ORD-4821-9930"
    private static var referenceLabel: Text { Text(verbatim: "Order ID") }
    private static let width: CGFloat = 280

    var body: some View {
        switch sample {
        case .searchField:
            SearchField(Self.prompt, text: .constant(""))
                .frame(width: Self.width)
        case .searchFieldWithText:
            SearchField(Self.prompt, text: .constant(Self.query))
                .frame(width: Self.width)
        case .searchFieldSubmitting:
            SearchField(Self.prompt, text: .constant(Self.query), isSubmitting: true)
                .frame(width: Self.width)
        case .searchSuggestionRow:
            SearchSuggestionRow(Self.suggestion, highlights: [0..<3], index: 0, onFill: {}, onChoose: {})
                .frame(width: Self.width)
        case .searchSuggestionRowRecent:
            SearchSuggestionRow(Self.recent, highlights: [0..<3], kind: .recent, index: 1, onDelete: {}, onChoose: {})
                .frame(width: Self.width)
        case .searchSuggestionRowCategory:
            SearchSuggestionRow(Self.categorySuggestion, kind: .category, index: 2, onChoose: {})
                .frame(width: Self.width)
        case .codeField:
            CodeField(code: .constant(""))
        case .codeFieldTyped:
            CodeField(code: .constant("4821"))
        case .codeFieldInvalid:
            CodeField(code: .constant("482193"), isInvalid: true)
        case .codeFieldAlphanumeric:
            CodeField(code: .constant("A7"), length: 4, characters: .alphanumeric)
        case .copyableText:
            CopyableText(Self.coupon)
        case .copyableTextLabelled:
            CopyableText(Self.reference, label: Self.referenceLabel)
        }
    }
}
