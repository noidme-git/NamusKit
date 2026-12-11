import Foundation
import NamusKitCore
import Testing
@testable import NamusKitUI

/// The kit's views and modifiers that write to the log, each under the category its events declare beside it.
///
/// The list lives with the tests, so the kit's own logging code names no component: ``LogCoverageTests`` draws each
/// one under a log, and checks that this list holds every category the kit's sources declare.
enum LoggedComponent: String, CaseIterable {
    /// `.theme(_:)` and `componentTokens(_:_:)`: a theme installed or changed, and the components a part of the app
    /// draws its own way.
    case theme
    /// ``ChipToggleStyle``: a chip turned on or off.
    case chip
    /// ``IconButton``: a tap.
    case iconButton
    /// `.fieldSurface(isFocused:isInvalid:)`: focus and validity.
    case field
    /// ``Banner``: shown, changed, closed.
    case banner
    /// ``EmptyState``: shown and changed.
    case emptyState
    /// The component gallery page: shown.
    case gallery
    /// ``CountdownText``: its phase as it appears, and each change of phase.
    case countdown
    /// ``VerificationBadge``: a tap to explain what was checked.
    case verificationBadge
    /// `concealed(_:label:)`: content hidden and shown.
    case concealed
    /// ``SymbolToggleStyle``: a symbol turned on or off.
    case symbolToggle
    /// ``QRCodeImage``: how drawing a code went.
    case qrCode
    /// ``SelectionMarkToggleStyle``: a checkbox turned on or off.
    case selectionMarkToggle
    /// ``HistogramRow``: a tap, and the app selecting it.
    case histogramRow
    /// ``SwipeActionBar``: a tap, and a button turned on or off.
    case swipeActionBar
    /// ``SearchField``: focus, a search submitted, the words cleared.
    case searchField
    /// ``SearchSuggestionRow``: chosen, filled in, deleted.
    case searchSuggestionRow
    /// `toast(item:edge:duration:content:)`: shown, announced, dismissed, its action used.
    case toast
    /// ``CodeField``: how much is typed, a paste, the code completed or invalid.
    case codeField
    /// ``CopyableText``: a copy.
    case copyableText
    /// ``AddressCard``: chosen, and asked to edit or delete.
    case addressCard

    /// The category its entries carry, as its events declare it.
    var category: String {
        switch self {
        case .theme: ThemeEvents.category
        case .chip: ChipToggle.category
        case .iconButton: IconButtonEvents.category
        case .field: FieldEvents.category
        case .banner: BannerEvents.category
        case .emptyState: EmptyStateEvents.category
        case .gallery: GalleryEvents.category
        case .countdown: CountdownEvents.category
        case .verificationBadge: VerificationBadgeEvents.category
        case .concealed: ConcealedEvents.category
        case .symbolToggle: SymbolToggle.category
        case .qrCode: QRCodeEvents.category
        case .selectionMarkToggle: SelectionMarkToggle.category
        case .histogramRow: HistogramRowEvents.category
        case .swipeActionBar: SwipeActionBarEvents.category
        case .searchField: SearchFieldEvents.category
        case .searchSuggestionRow: SearchSuggestionRowEvents.category
        case .toast: ToastEvents.category
        case .codeField: CodeFieldEvents.category
        case .copyableText: CopyableTextEvents.category
        case .addressCard: AddressCardEvents.category
        }
    }

    /// Every category the kit's sources declare with `static let category = "…"`, read from the files.
    static func declaredCategories() throws -> Set<String> {
        let sources = URL(filePath: #filePath)
            .deletingLastPathComponent() // Pages
            .deletingLastPathComponent() // NamusKitUITests
            .deletingLastPathComponent() // Tests
            .deletingLastPathComponent()
            .appending(path: "Sources/NamusKitUI")
        var categories = Set<String>()
        let files = FileManager.default.enumerator(at: sources, includingPropertiesForKeys: nil)
        while let file = files?.nextObject() as? URL {
            guard file.pathExtension == "swift" else { continue }
            let text = try String(contentsOf: file, encoding: .utf8)
            for match in text.matches(of: #/static let category = "([^"]*)"/#) {
                categories.insert(String(match.output.1))
            }
        }
        return categories
    }
}

/// The categories the logging components write under.
struct LoggedComponentTests {
    @Test("Each component writes under \"ui.\" and its name, in lower case", arguments: LoggedComponent.allCases)
    func categories(component: LoggedComponent) {
        let sink = InMemoryLogSink()
        Log(category: "app", sink: sink, minimumLevel: .warning).component(component.category).error("probe")
        #expect(sink.entries.map(\.category) == [component.category])
        #expect(component.category.wholeMatch(of: #/ui\.[a-z]+(-[a-z]+)*/#) != nil)
    }

    @Test("The components listed here are every one whose events declare a category in the kit's sources")
    func everyCategoryIsListed() throws {
        let listed = LoggedComponent.allCases.map(\.category)
        #expect(Set(listed).count == listed.count)
        #expect(try LoggedComponent.declaredCategories() == Set(listed))
    }
}
