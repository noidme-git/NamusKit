import NamusKitCore
import SwiftUI

/// One entry under a search field while people type: a recent search, a suggested one, or a category, with the parts
/// that match what was typed in bold, and a button that puts it in the field to keep editing.
///
/// A symbol at the leading edge says which kind it is, a clock for a recent search, a magnifying glass for a
/// suggestion and a grid for a category, and the words follow, the matched parts in bold, as ``MatchHighlightText``
/// draws them. Given a `scope`, the app's words for where the suggestion searches, such as "in Audio", the row shows
/// them under its words in the theme's quieter text. ``photo(_:)`` shows a small photo of the suggestion, such as a
/// product's, in place of the symbol. The kit never searches: pass the matches the app's search found, such as
/// NamusKitSearch's highlight ranges. Tapping the row chooses it; the trailing arrow, the kit's borderless
/// ``IconButton``, fills the field with it instead. A recent search people can delete moves aside when swiped towards
/// the leading edge, uncovering a bin, and is deleted when let go past the threshold. The row is at least as tall as
/// the theme's rows, and its symbols come from ``SearchSuggestionRowTokens``.
///
/// ```swift
/// ForEach(Array(suggestions.enumerated()), id: \.element.id) { index, suggestion in
///     SearchSuggestionRow(
///         suggestion.text,
///         highlights: suggestion.highlights,
///         kind: suggestion.isRecent ? .recent : .suggestion,
///         index: index,
///         onFill: { query = suggestion.text },
///         onDelete: suggestion.isRecent ? { recents.remove(suggestion) } : nil
///     ) {
///         search(suggestion.text)
///     }
/// }
/// ```
///
/// Its words are a `String`, since the matches are offsets in it. VoiceOver reads the row as a button: the words, then
/// the scope, then the kind, "Red shoes, suggestion", or "Wireless earbuds, in Audio, suggestion"; a recent search
/// people can delete offers "Delete" among its actions, so no one needs the swipe. The fill button is "Fill In Red
/// shoes", which Voice Control also answers to as "Fill In". Both show the theme's focus ring under a keyboard.
///
/// It writes to the log under "ui.search-suggestion-row": at info when a person chooses the row, with its kind and its
/// place in the list, fills the field with it, or deletes it, with whether a swipe or the named action did. Never its
/// words or its scope.
///
/// Don't use it for a search result: that's the app's own row for what was found. Don't search inside it: the matches
/// come from the app.
///
/// - Made of: an ``Icon`` of its kind with an ``IconOverhangRoom``, a ``MatchHighlightText`` of its words and the
///   app's scope under them, each with a ``TextMarkRoom`` above and below, and an ``IconButton`` to fill the field;
///   the kit's edge swipe for a recent search people can delete.
/// - Used by: ``photo(_:)``, which leads it with a photo, and an app's search suggestions, recent searches and
///   categories under a ``SearchField``.
public struct SearchSuggestionRow: View {
    /// What a suggestion is.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// A search the person made before.
        case recent
        /// A search the app suggests for what was typed.
        case suggestion
        /// A category of things to browse, rather than words to search for.
        case category
    }

    let text: String
    let highlights: [Range<Int>]
    let kind: Kind
    let scope: Text?
    let index: Int
    let onFill: (() -> Void)?
    let onDelete: (() -> Void)?
    let onChoose: () -> Void

    /// Creates a suggestion row.
    ///
    /// - Parameters:
    ///   - text: The suggestion's words, shown as they are.
    ///   - highlights: The parts that match what was typed, as ranges of character offsets in `text`; none by default.
    ///   - kind: What the suggestion is; a suggestion by default.
    ///   - scope: The app's words for where it searches, such as "in Audio", shown under its words; none by
    ///     default.
    ///   - index: Its place in the list, from 0: what the log writes.
    ///   - onFill: What filling the search field with it does; nil for no fill button.
    ///   - onDelete: What deleting it does, for a recent search; nil for a row people can't delete.
    ///   - onChoose: What choosing it does.
    public init(
        _ text: String,
        highlights: [Range<Int>] = [],
        kind: Kind = .suggestion,
        scope: Text? = nil,
        index: Int,
        onFill: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onChoose: @escaping () -> Void
    ) {
        self.text = text
        self.highlights = highlights
        self.kind = kind
        self.scope = scope
        self.index = index
        self.onFill = onFill
        self.onDelete = onDelete
        self.onChoose = onChoose
    }

    /// The row.
    public var body: some View {
        laidOut(leading: SearchSuggestionKindSymbol(kind: kind))
    }

    /// The row with `leading` at its leading edge: its kind's symbol, or what leads in its place.
    func laidOut(leading: some View) -> some View {
        SearchSuggestionRowLayout(row: self, leading: leading)
    }

    /// The row with `photo` leading its words in place of its kind's symbol, and the symbol where there's none: one
    /// layout either way, so a photo that arrives after the row shows keeps the row, and VoiceOver's focus on it.
    func laidOut<Photo: View>(photo: Photo?) -> some View {
        laidOut(leading: SearchSuggestionLeading(kind: kind, photo: photo))
    }
}

/// A suggestion row laid out around the part at its leading edge: the kind's symbol, or the photo `photo(_:)` loads
/// in its place. The one place the row is laid out, so both read, act and write alike.
struct SearchSuggestionRowLayout<Leading: View>: View {
    /// The row's words, kind, place and actions.
    let row: SearchSuggestionRow
    /// What leads the words.
    let leading: Leading

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let tokens = theme.components.searchSuggestionRow
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        HStack(spacing: spacing) {
            choice(spacing: spacing)
            if let onFill = row.onFill {
                IconButton(
                    title: SearchSuggestionRowLook.fillName(row.text),
                    otherNames: [SearchSuggestionRowLook.otherFillName],
                    systemImage: tokens.fillSymbol ?? SearchSuggestionRowLook.fillSymbol,
                    style: .borderless(.accent),
                    role: nil
                ) {
                    SearchSuggestionRowLook.fill(
                        index: row.index,
                        events: SearchSuggestionRowEvents(log: log),
                        onFill: onFill
                    )
                }
                .controlSize(.small)
            }
        }
    }

    /// The button that chooses the suggestion: what leads it and its words, swiped aside to delete a recent search.
    @ViewBuilder
    private func choice(spacing: CGFloat) -> some View {
        let button = Button {
            SearchSuggestionRowLook.choose(
                kind: row.kind,
                index: row.index,
                events: SearchSuggestionRowEvents(log: log),
                onChoose: row.onChoose
            )
        } label: {
            HStack(spacing: spacing) {
                leading
                words
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: theme.density.minimumRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.roundedRectangle(radius: theme.corners.small)))
        .viewAccessibility(SearchSuggestionRowLook.accessibility(text: row.text, kind: row.kind, scope: row.scope))
        if let onDelete = row.onDelete {
            button.edgeSwipeAction(
                edge: .trailing,
                systemImage: SearchSuggestionRowLook.deleteSymbol,
                label: SearchSuggestionRowLook.deleteName
            ) { source in
                SearchSuggestionRowLook.delete(
                    index: row.index,
                    source: source,
                    events: SearchSuggestionRowEvents(log: log),
                    onDelete: onDelete
                )
            }
        } else {
            button
        }
    }

    /// The suggestion's words, and the app's scope under them, each with room for the marks some scripts draw past
    /// the line.
    private var words: some View {
        VStack(alignment: .leading, spacing: 0) {
            MatchHighlightText(row.text, highlights: row.highlights)
                .textMarkRoom(.vertical)
            if let scope = row.scope {
                scope
                    .textLook(SearchSuggestionRowLook.scopeLook)
                    .textMarkRoom(.vertical)
            }
        }
    }
}

/// The symbol of a suggestion's kind at the row's leading edge: its tokens', else the kit's, with room at that edge
/// where it reaches past its box, as a recent search's clock does left to right, so it stays inside the row.
struct SearchSuggestionKindSymbol: View {
    let kind: SearchSuggestionRow.Kind

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let symbol = SearchSuggestionRowLook.symbol(of: kind, tokens: theme.components.searchSuggestionRow)
        Icon(systemImage: symbol).iconOverhangRoom(symbol, except: .trailing)
    }
}

/// What leads a suggestion's words: a photo where the row has one, else its kind's symbol. The row around it stays
/// one view whichever leads.
struct SearchSuggestionLeading<Photo: View>: View {
    let kind: SearchSuggestionRow.Kind
    /// The photo in the symbol's place; nil for the symbol.
    let photo: Photo?

    var body: some View {
        if let photo {
            photo
        } else {
            SearchSuggestionKindSymbol(kind: kind)
        }
    }
}

/// What a search suggestion row shows, what VoiceOver hears of it, and what its actions do.
enum SearchSuggestionRowLook {
    /// The fill button's symbol, unless the tokens give another.
    static let fillSymbol = "arrow.up.backward"
    /// The symbol a swipe to delete uncovers.
    static let deleteSymbol = "trash"
    /// How the app's scope looks under the words: the theme's quieter supporting text.
    static let scopeLook = TextLook(.secondary)

    /// The symbol before a suggestion of `kind`: the tokens', else a clock for a recent search, a magnifying glass for
    /// a suggestion and a grid for a category.
    static func symbol(of kind: SearchSuggestionRow.Kind, tokens: SearchSuggestionRowTokens) -> String {
        switch kind {
        case .recent: tokens.recentSymbol ?? "clock.arrow.circlepath"
        case .suggestion: tokens.suggestionSymbol ?? "magnifyingglass"
        case .category: tokens.categorySymbol ?? "square.grid.2x2"
        }
    }

    /// What VoiceOver hears of the row's button: its words, then the app's `scope` where there's one, then its kind,
    /// "Wireless earbuds, in Audio, suggestion"; Voice Control answers to its words.
    static func accessibility(
        text: String,
        kind: SearchSuggestionRow.Kind,
        scope: Text? = nil
    ) -> ViewAccessibility {
        let words = Text(verbatim: text)
        return ViewAccessibility(
            label: .words(.given(scope.flatMap { SpokenList.joined([words, $0]) } ?? words)),
            value: .kit(kindWords(kind)),
            inputLabels: [.given(words)]
        )
    }

    /// The words for a suggestion's kind, which VoiceOver reads after its words.
    static func kindWords(_ kind: SearchSuggestionRow.Kind) -> LocalizedStringResource {
        switch kind {
        case .recent:
            LocalizedStringResource(
                "Recent search",
                bundle: #bundle,
                comment: "VoiceOver's value for a row under a search field: a search the person made before."
            )
        case .suggestion:
            LocalizedStringResource(
                "Suggestion",
                bundle: #bundle,
                comment: "VoiceOver's value for a row under a search field: a search the app suggests."
            )
        case .category:
            LocalizedStringResource(
                "Category",
                bundle: #bundle,
                comment: "VoiceOver's value for a row under a search field: a category of things to browse."
            )
        }
    }

    /// "Fill In Red shoes": the fill button's name, with the suggestion's words.
    static func fillName(_ text: String) -> Text {
        Text(
            "Fill In \(text)",
            bundle: #bundle,
            comment: """
                The spoken name of the arrow button on a search suggestion, then the suggestion's words: it puts them \
                in the search field to keep editing, such as Fill In Red shoes.
                """
        )
    }

    /// "Fill In": another name Voice Control answers to for the fill button.
    static var otherFillName: Text {
        Text(
            "Fill In",
            bundle: #bundle,
            comment: """
                Another name Voice Control answers to for the arrow button that puts a suggestion in a search field.
                """
        )
    }

    /// "Delete": the action that deletes a recent search, offered in place of the swipe; the kit's one word for it.
    static var deleteName: Text {
        Text(KitWords.delete)
    }

    /// What choosing the row does: writes it to `events`, with its kind and place, then runs `onChoose`.
    static func choose(
        kind: SearchSuggestionRow.Kind,
        index: Int,
        events: SearchSuggestionRowEvents,
        onChoose: () -> Void
    ) {
        events.chosen(kind: kind, index: index)
        onChoose()
    }

    /// What the fill button does: writes it to `events`, with the row's place, then runs `onFill`.
    static func fill(index: Int, events: SearchSuggestionRowEvents, onFill: () -> Void) {
        events.filled(index: index)
        onFill()
    }

    /// What deleting the row does: writes it to `events`, with its place and whether a swipe or the named action did,
    /// then runs `onDelete`.
    static func delete(index: Int, source: ActionSource, events: SearchSuggestionRowEvents, onDelete: () -> Void) {
        events.deleted(index: index, source: source)
        onDelete()
    }
}

/// What a search suggestion row writes to the log, under "ui.search-suggestion-row": a person choosing it, filling the
/// field with it, or deleting it, with its place in the list. Never its words.
struct SearchSuggestionRowEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.search-suggestion-row"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// A person chose the row of `kind` at `index`.
    func chosen(kind: SearchSuggestionRow.Kind, index: Int) {
        log.info("chosen kind=\(name: kind) index=\(index)")
    }

    /// A person filled the search field with the row at `index`.
    func filled(index: Int) {
        log.info("filled index=\(index)")
    }

    /// A person deleted the recent search at `index`, by a swipe or by the named action: the source's own name,
    /// `gesture` or `accessibilityAction`, as every kit view that acts on either writes it.
    func deleted(index: Int, source: ActionSource) {
        log.info("recentDeleted index=\(index) source=\(name: source)")
    }
}

#Preview("Search suggestion row") {
    ThemesPreview {
        VStack(spacing: 0) {
            SearchSuggestionRow(
                String("Red running shoes"),
                highlights: [0..<3],
                kind: .recent,
                index: 0,
                onDelete: {},
                onChoose: {}
            )
            SearchSuggestionRow(String("Red sandals"), highlights: [0..<3], index: 1, onFill: {}, onChoose: {})
            SearchSuggestionRow(String("Footwear"), kind: .category, index: 2, onChoose: {})
            SearchSuggestionRow(
                String("Wireless earbuds"),
                highlights: [0..<8],
                scope: Text(verbatim: "in Audio"),
                index: 3,
                onChoose: {}
            )
        }
        .frame(width: 280)
    }
}
