import SwiftUI

/// The states the shop's search is shown in: nothing typed, with the recent searches and search by voice and by
/// photo in the field; the same while the microphone isn't allowed; products suggested for what was typed, each with
/// its photo; and a search that finds nothing.
enum ProductSearchState: PageState {
    case idle
    case voiceDenied
    case suggestions
    case noResults

    static let gallery = ProductSearchState.idle
}

/// A product the search suggests: the product, the part of its name that matched what was typed, as character
/// offsets, and the aisle it's found in.
struct ProductSuggestion: Equatable, Identifiable {
    /// The product.
    let product: SampleProduct
    /// The part of its name that matched, as character offsets in it.
    let highlights: [Range<Int>]
    /// The aisle it's found in, such as "Clothing".
    let aisle: String

    var id: String {
        product.id
    }
}

/// What the shop's search holds: what was typed, the recent searches, and whether the microphone is allowed, and what
/// it suggests from them. A value the page keeps; every change a person makes goes through it.
struct ProductSearch: Equatable {
    /// How many products the search suggests at most.
    static let limit = 5
    /// The aisle each product is found in.
    static let aisles = [
        "Clothing": ["p01", "p02", "p05", "p06", "p18", "p19", "p22"],
        "Accessories": ["p03", "p04", "p15", "p16", "p17", "p23"],
        "Home": ["p07", "p08", "p09", "p10", "p11", "p12", "p20", "p21"],
        "Footwear": ["p13", "p14"],
        "Fitness": ["p24"]
    ]

    /// What was typed.
    var query: String
    /// The searches people ran before, newest first.
    private(set) var recents = ["running shoes", "cotton kurta", "steel bottle"]
    /// Whether the app may use the microphone to search by voice.
    let allowsVoice: Bool

    /// The search as `state` shows it.
    init(_ state: ProductSearchState) {
        allowsVoice = state != .voiceDenied
        switch state {
        case .idle, .voiceDenied: query = ""
        case .suggestions: query = "cotton"
        case .noResults: query = "umbrella"
        }
    }

    /// The products whose names hold what was typed, whatever its case, in the shop's order, at most ``limit``; none
    /// while nothing but spaces is typed.
    var suggestions: [ProductSuggestion] {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return [] }
        let found = SampleShop.products.compactMap { product -> ProductSuggestion? in
            let name = product.name
            guard let match = name.range(of: words, options: .caseInsensitive) else { return nil }
            let start = name.distance(from: name.startIndex, to: match.lowerBound)
            let end = name.distance(from: name.startIndex, to: match.upperBound)
            let aisle = Self.aisles.first { $0.value.contains(product.id) }?.key ?? ""
            return ProductSuggestion(product: product, highlights: [start..<end], aisle: aisle)
        }
        return Array(found.prefix(Self.limit))
    }

    /// What the search shows: the recent searches while nothing is typed, the products suggested, or the empty page
    /// where none match.
    var phase: ContentPhase {
        guard !query.trimmingCharacters(in: .whitespaces).isEmpty else { return .loaded }
        return suggestions.isEmpty ? .empty : .loaded
    }

    /// Searches the recent search at `index` again.
    mutating func choose(recentAt index: Int) {
        guard recents.indices.contains(index) else { return }
        query = recents[index]
    }

    /// Removes the recent search at `index`.
    mutating func removeRecent(at index: Int) {
        guard recents.indices.contains(index) else { return }
        recents.remove(at: index)
    }

    /// Keeps what was typed among the recent searches, first, and once.
    mutating func remember() {
        let words = query.trimmingCharacters(in: .whitespaces)
        guard !words.isEmpty else { return }
        recents.removeAll { $0 == words }
        recents.insert(words, at: 0)
    }
}

/// The shop's search: the kit's search field, with search by voice and by photo inside it; before anything is typed,
/// the recent searches; as people type, the products whose names hold the words, each with its photo, the matched part
/// in bold and its aisle; and where none match, a page that says so.
///
/// It fills the search template with the kit's ``SearchField`` in place of the system's, its microphone dimmed with
/// its reason, under the field, while the app may not use it; ``SearchSuggestionRow``s with a product's photo and its
/// aisle as the scope, each opening the product's page and filling the field from its arrow, under a
/// ``SectionHeader``; the recent searches as suggestion rows that can be deleted; and an ``EmptyState``. Opening a
/// product keeps the search among the recent ones. The sample has no microphone or camera: their taps do nothing
/// but what the field writes. The page writes nothing of its own: the field, the rows and the template write theirs,
/// never what was typed.
struct ProductSearchPage: View {
    @State private var search: ProductSearch
    @State private var opened: String?

    /// The search in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: ProductSearchState) {
        _search = State(initialValue: ProductSearch(state))
    }

    /// The field's search by voice and by photo: voice dimmed with its reason while `search` may not use the
    /// microphone.
    static func accessories(for search: ProductSearch) -> [SearchField.Accessory] {
        let voiceReason = Text(verbatim: "Allow the microphone in Settings to search by voice")
        return [
            SearchField.Accessory(
                String("Search by voice"),
                systemImage: "mic",
                disabledReason: search.allowsVoice ? nil : voiceReason
            ) {},
            SearchField.Accessory(String("Search by photo"), systemImage: "camera") {}
        ]
    }

    var body: some View {
        SearchTemplate(text: $search.query, phase: search.phase) {
            Section {
                ForEach(search.suggestions.enumerated(), id: \.element.id) { index, suggestion in
                    SearchSuggestionRow(
                        suggestion.product.name,
                        highlights: suggestion.highlights,
                        scope: Text(verbatim: "in \(suggestion.aisle)"),
                        index: index,
                        onFill: { search.query = suggestion.product.name },
                        onChoose: { open(suggestion.product.id) }
                    )
                    .photo(ImageReference(id: suggestion.product.id))
                }
            } header: {
                SectionHeader(Text(verbatim: "Products"))
            }
        } suggestions: {
            if !search.recents.isEmpty {
                Section {
                    ForEach(search.recents.enumerated(), id: \.element) { index, recent in
                        SearchSuggestionRow(
                            recent,
                            kind: .recent,
                            index: index,
                            onDelete: { search.removeRecent(at: index) },
                            onChoose: { search.choose(recentAt: index) }
                        )
                    }
                } header: {
                    SectionHeader(Text(verbatim: "Recent Searches"))
                }
            }
        } noResults: {
            EmptyState(
                Text(verbatim: "No products found"),
                systemImage: "magnifyingglass",
                description: Text(verbatim: "Check the spelling, or try a shorter word.")
            )
        }
        .searchField(SearchField(
            String("Search for products"),
            text: $search.query,
            accessories: Self.accessories(for: search)
        ))
        .navigationTitle(Text(verbatim: "Search"))
        .navigationDestination(item: $opened) { id in
            ProductDetailPage(state: .variants, product: SampleShop.product(id))
        }
    }

    /// Keeps the search among the recent ones and opens the product `id`.
    private func open(_ id: String) {
        search.remember()
        opened = id
    }
}

#Preview("Product search") {
    PagePreview(.productSearch) { (state: ProductSearchState) in
        ProductSearchPage(state: state)
    }
}
