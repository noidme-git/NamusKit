import NamusKitUI
import SwiftUI

/// The samples of the components people type or copy into: the search field, the suggestion rows under it, the code
/// field, the copyable text, the coupon field, the passcode pad, the bar that finds words in a conversation, and the
/// overlay that listens for a search.
enum EntrySample: String, CaseIterable {
    case searchField
    case searchFieldWithText
    case searchFieldSubmitting
    case searchFieldAccessories
    case searchFieldAccessoryUnavailable
    case searchFieldButton
    case searchFieldPrompts
    case searchSuggestionRow
    case searchSuggestionRowRecent
    case searchSuggestionRowCategory
    case searchSuggestionRowScope
    case searchSuggestionRowPhoto
    case codeField
    case codeFieldTyped
    case codeFieldInvalid
    case codeFieldAlphanumeric
    case copyableText
    case copyableTextLabelled
    case couponField
    case couponFieldApplied
    case couponFieldRejected
    case numberPad
    case numberPadLocked
    case findBar
    case findBarNoResults
    case completionList
    case voiceSearchOverlay
}

/// One of the entry samples, drawn with the theme above it.
struct EntrySampleView: View {
    let sample: EntrySample

    // The samples' words are shown as they are, so they never reach the kit's String Catalog.
    private static let prompt = "Search brands"
    private static let query = "Red shoes"
    /// The prompt as a `Text`, the first of the sample's prompts that take turns.
    private static var promptText: Text { Text(verbatim: prompt) }
    /// The reason the sample's microphone is dimmed.
    static var microphoneReason: Text { Text(verbatim: "Microphone access is off in Settings") }
    private static let suggestion = "Red running shoes"
    private static let recent = "Red sandals"
    private static let categorySuggestion = "Footwear"
    static var scope: Text { Text(verbatim: "in Sports shoes") }
    private static let coupon = "SAVE10"
    private static let reference = "ORD-4821-9930"
    private static var referenceLabel: Text { Text(verbatim: "Order ID") }
    private static let width: CGFloat = 280
    private static let barWidth: CGFloat = 360
    /// The note under an applied coupon.
    static var couponMessage: Text { Text(verbatim: "₹100 off") }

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
        case .searchFieldAccessories:
            SearchField(Self.prompt, text: .constant(""), accessories: [
                SearchField.Accessory(String("Search by voice"), systemImage: "mic") {},
                SearchField.Accessory(String("Search by photo"), systemImage: "camera") {}
            ])
            .frame(width: Self.width)
        case .searchFieldAccessoryUnavailable:
            SearchField(Self.prompt, text: .constant(""), accessories: [
                SearchField.Accessory(
                    String("Search by voice"),
                    systemImage: "mic",
                    disabledReason: Self.microphoneReason
                ) {}
            ])
            .frame(width: Self.width)
        case .searchFieldButton:
            // A home screen's header: the button opens the app's search page.
            SearchField(Self.prompt) {}
                .frame(width: Self.width)
        case .searchFieldPrompts:
            // The app's suggestions take turns while the field is empty.
            SearchField(text: .constant(""), prompts: [Self.promptText, Text(verbatim: "Search colours")])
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
        case .searchSuggestionRowScope:
            SearchSuggestionRow(Self.suggestion, highlights: [0..<3], scope: Self.scope, index: 3, onChoose: {})
                .frame(width: Self.width)
        case .searchSuggestionRowPhoto:
            SearchSuggestionRow(Self.suggestion, highlights: [0..<3], scope: Self.scope, index: 4, onChoose: {})
                .photo(ImageReference(id: "sample-photo"))
                .imageLoader(SampleImageLoader())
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
        case .couponField:
            CouponField(code: .constant(""), status: .unapplied) { _ in } remove: {}
                .frame(width: Self.width)
        case .couponFieldApplied:
            CouponField(code: .constant(Self.coupon), status: .applied(message: Self.couponMessage)) { _ in } remove: {}
                .frame(width: Self.width)
        case .couponFieldRejected:
            CouponField(code: .constant("OLD50"), status: .rejected(.expired)) { _ in } remove: {}
                .frame(width: Self.width)
        case .numberPad:
            NumberPad(code: .constant("48"), length: 6) {}
        case .numberPadLocked:
            LockedPadSample()
        case .findBar:
            FindBar(text: .constant("six"), current: 1, total: 12) {} onNext: {}
                .frame(width: Self.barWidth)
        case .findBarNoResults:
            FindBar(text: .constant("platform"), current: 0, total: 0) {} onNext: {}
                .frame(width: Self.barWidth)
        case .completionList:
            // Room under the field for the list, which floats past its edge.
            VStack(spacing: 0) {
                SearchField(Self.peoplePrompt, text: .constant("a"))
                    .completionList(isPresented: .constant(true), items: SampleName.people) { _ in } row: { name in
                        ListRow(name.id) {
                            Avatar(name.id, size: .small)
                        }
                    }
                Spacer(minLength: 0)
            }
            .frame(width: Self.width, height: Self.completionHeight)
        case .voiceSearchOverlay:
            // Hearing: what the app recognised so far over the levels of the voice, with the app's Stop.
            VoiceSearchOverlay(
                phase: .hearing(transcript: Text(verbatim: Self.suggestion)),
                levels: Self.voiceLevels,
                language: Text(verbatim: "English (India)"),
                stopTitle: Text(verbatim: "Stop listening"),
                onStop: {},
                onCancel: {},
                onRetry: {},
                denied: { EmptyView() }
            )
            .frame(width: Self.barWidth, height: Self.overlayHeight)
        }
    }

    /// The field and the room the list takes under it.
    private static let completionHeight: CGFloat = 260
    private static let peoplePrompt = "Search people"
    /// The voice search overlay's levels, oldest first, and its height.
    private static let voiceLevels = [0.2, 0.5, 0.9, 0.6, 0.3, 0.7, 0.4]
    private static let overlayHeight: CGFloat = 420
}

/// A person a completion list can name, by name.
private struct SampleName: Identifiable {
    let id: String

    static let people = ["Asha Rao", "Arjun Mehta", "Ravi Kumar"].map(SampleName.init)
}

/// A passcode pad locked for five minutes from when it first appears, so it counts down rather than starting again at
/// each update.
private struct LockedPadSample: View {
    @State private var start = Date.now

    var body: some View {
        NumberPad(code: .constant(""), length: 6, lockedUntil: start.addingTimeInterval(5 * 60))
    }
}
