import NamusKitCore
import SwiftUI

/// One entry under a search field while people type: a recent search, a suggested one, or a category, with the parts
/// that match what was typed in bold, and a button that puts it in the field to keep editing.
///
/// A symbol at the leading edge says which kind it is, a clock for a recent search, a magnifying glass for a
/// suggestion and a grid for a category, and the words follow, the matched parts in bold, as ``MatchHighlightText``
/// draws them. The kit never searches: pass the matches the app's search found, such as NamusKitSearch's highlight
/// ranges. Tapping the row chooses it; the trailing arrow, the kit's borderless ``IconButton``, fills the field with
/// it instead. A recent search people can delete moves aside when swiped towards the leading edge, uncovering a bin,
/// and is deleted when let go past the threshold. The row is at least as tall as the theme's rows, and its symbols come
/// from ``SearchSuggestionRowTokens``.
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
/// the kind, "Red shoes, suggestion"; a recent search people can delete offers "Delete" among its actions, so no one
/// needs the swipe. The fill button is "Fill in Red shoes", which Voice Control also answers to as "Fill in". Both show
/// the theme's focus ring under a keyboard.
///
/// It writes to the log under "ui.search-suggestion-row": at info when a person chooses the row, with its kind and its
/// place in the list, fills the field with it, or deletes it, with whether a swipe or the named action did. Never its
/// words.
///
/// Don't use it for a search result: that's the app's own row for what was found. Don't search inside it: the matches
/// come from the app.
///
/// - Made of: an ``Icon`` of its kind, a ``MatchHighlightText`` of its words, and an ``IconButton`` to fill the field;
///   the kit's edge swipe for a recent search people can delete.
/// - Used by: an app's search suggestions, recent searches and categories under a ``SearchField``.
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

    private let text: String
    private let highlights: [Range<Int>]
    private let kind: Kind
    private let index: Int
    private let onFill: (() -> Void)?
    private let onDelete: (() -> Void)?
    private let onChoose: () -> Void

    /// Creates a suggestion row.
    ///
    /// - Parameters:
    ///   - text: The suggestion's words, shown as they are.
    ///   - highlights: The parts that match what was typed, as ranges of character offsets in `text`; none by default.
    ///   - kind: What the suggestion is; a suggestion by default.
    ///   - index: Its place in the list, from 0: what the log writes.
    ///   - onFill: What filling the search field with it does; nil for no fill button.
    ///   - onDelete: What deleting it does, for a recent search; nil for a row people can't delete.
    ///   - onChoose: What choosing it does.
    public init(
        _ text: String,
        highlights: [Range<Int>] = [],
        kind: Kind = .suggestion,
        index: Int,
        onFill: (() -> Void)? = nil,
        onDelete: (() -> Void)? = nil,
        onChoose: @escaping () -> Void
    ) {
        self.text = text
        self.highlights = highlights
        self.kind = kind
        self.index = index
        self.onFill = onFill
        self.onDelete = onDelete
        self.onChoose = onChoose
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The row.
    public var body: some View {
        let tokens = theme.components.searchSuggestionRow
        let spacing = TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.medium)
        HStack(spacing: spacing) {
            choice(tokens: tokens, spacing: spacing)
            if let onFill {
                IconButton(
                    title: SearchSuggestionRowLook.fillName(text),
                    otherNames: [SearchSuggestionRowLook.otherFillName],
                    systemImage: tokens.fillSymbol ?? SearchSuggestionRowLook.fillSymbol,
                    style: .borderless(.accent),
                    role: nil
                ) {
                    SearchSuggestionRowLook.fill(
                        index: index,
                        events: SearchSuggestionRowEvents(log: log),
                        onFill: onFill
                    )
                }
                .controlSize(.small)
            }
        }
    }

    /// The button that chooses the suggestion: its symbol and its words, swiped aside to delete a recent search.
    @ViewBuilder
    private func choice(tokens: SearchSuggestionRowTokens, spacing: CGFloat) -> some View {
        let button = Button {
            SearchSuggestionRowLook.choose(
                kind: kind,
                index: index,
                events: SearchSuggestionRowEvents(log: log),
                onChoose: onChoose
            )
        } label: {
            HStack(spacing: spacing) {
                Icon(systemImage: SearchSuggestionRowLook.symbol(of: kind, tokens: tokens))
                MatchHighlightText(text, highlights: highlights)
                    .frame(maxWidth: .infinity, alignment: .leading)
            }
            .frame(minHeight: theme.density.minimumRowHeight)
            .contentShape(Rectangle())
        }
        .buttonStyle(MarkButtonStyle(focusShape: SurfaceShape.roundedRectangle(radius: theme.corners.small)))
        .viewAccessibility(SearchSuggestionRowLook.accessibility(text: text, kind: kind))
        if let onDelete {
            button.edgeSwipeAction(
                edge: .trailing,
                systemImage: SearchSuggestionRowLook.deleteSymbol,
                label: SearchSuggestionRowLook.deleteName
            ) { source in
                SearchSuggestionRowLook.delete(
                    index: index,
                    source: source,
                    events: SearchSuggestionRowEvents(log: log),
                    onDelete: onDelete
                )
            }
        } else {
            button
        }
    }
}

/// What a search suggestion row shows, what VoiceOver hears of it, and what its actions do.
enum SearchSuggestionRowLook {
    /// The fill button's symbol, unless the tokens give another.
    static let fillSymbol = "arrow.up.backward"
    /// The symbol a swipe to delete uncovers.
    static let deleteSymbol = "trash"

    /// The symbol before a suggestion of `kind`: the tokens', else a clock for a recent search, a magnifying glass for
    /// a suggestion and a grid for a category.
    static func symbol(of kind: SearchSuggestionRow.Kind, tokens: SearchSuggestionRowTokens) -> String {
        switch kind {
        case .recent: tokens.recentSymbol ?? "clock.arrow.circlepath"
        case .suggestion: tokens.suggestionSymbol ?? "magnifyingglass"
        case .category: tokens.categorySymbol ?? "square.grid.2x2"
        }
    }

    /// What VoiceOver hears of the row's button: its words, then its kind, "Red shoes, suggestion"; Voice Control
    /// answers to its words.
    static func accessibility(text: String, kind: SearchSuggestionRow.Kind) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.given(Text(verbatim: text))),
            value: .kit(kindWords(kind)),
            inputLabels: [.given(Text(verbatim: text))]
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

    /// "Fill in Red shoes": the fill button's name, with the suggestion's words.
    static func fillName(_ text: String) -> Text {
        Text(
            "Fill in \(text)",
            bundle: #bundle,
            comment: """
                The spoken name of the arrow button on a search suggestion, then the suggestion's words: it puts them \
                in the search field to keep editing, such as Fill in Red shoes.
                """
        )
    }

    /// "Fill in": another name Voice Control answers to for the fill button.
    static var otherFillName: Text {
        Text(
            "Fill in",
            bundle: #bundle,
            comment: """
                Another name Voice Control answers to for the arrow button that puts a suggestion in a search field.
                """
        )
    }

    /// "Delete": the action that deletes a recent search, offered in place of the swipe.
    static var deleteName: Text {
        Text(
            "Delete",
            bundle: #bundle,
            comment: "The name of the action that deletes a recent search from the list under a search field."
        )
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

    /// A person deleted the recent search at `index`, by a swipe or by the named action.
    func deleted(index: Int, source: ActionSource) {
        let source = source == .gesture ? "swipe" : "action"
        log.info("recentDeleted index=\(index) source=\(public: source)")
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
        }
        .frame(width: 280)
    }
}
