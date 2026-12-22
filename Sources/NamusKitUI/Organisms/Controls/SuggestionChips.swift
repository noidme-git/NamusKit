import NamusKitCore
import SwiftUI

/// Suggestions people tap, in a row of chips that scrolls sideways: icebreakers, quick replies such as "Is this still
/// available?", smart replies, or templates for a first message.
///
/// Each suggestion is a chip people act on, drawn as the theme's chips are, with the theme's edge for controls where
/// it draws one; the row scrolls when they don't fit, and the first sits at the leading edge in every layout direction.
/// A tap tells the app which suggestion was chosen, by its place, and the app decides whether it fills the composer or
/// sends at once. With no suggestions the row draws nothing. The symbol before each chip and the spacing come from
/// ``SuggestionChipsTokens``, and the chips' look from ``ChipTokens``. Each tap plays the theme's selection haptic.
///
/// ```swift
/// let replies = ["Is this still available?", "Can you do ₹500?", "Where can we meet?"]
///
/// SuggestionChips(replies) { index in
///     composer.text = replies[index]
/// }
/// ```
///
/// VoiceOver reads a group named "Suggestions", holding a button for each suggestion, named by its words; Voice Control
/// answers to each by its words, and each takes the keyboard's focus ring.
///
/// It writes to the log under "ui.suggestion-chips": at debug how many suggestions it shows, as they appear and change;
/// at info the place of the one chosen. Never the words.
///
/// Don't use it for a choice that stays on, such as a filter: that's a ``ChipGroup`` or ``ChipToggleStyle``. Don't
/// send a suggestion on the person's behalf without their tap.
///
/// - Made of: a chip as the label of each suggestion's button, in a horizontal scroll view.
/// - Used by: an app's composers, seller chats, match openers and interest messages.
public struct SuggestionChips: View {
    private let suggestions: [Text]
    private let onChoose: (Int) -> Void

    /// Creates a row of suggestions shown as they are.
    ///
    /// - Parameters:
    ///   - suggestions: The suggestions' words, in order.
    ///   - onChoose: What choosing one does, given its place in `suggestions`, from 0.
    @_disfavoredOverload
    public init<Suggestion: StringProtocol>(_ suggestions: [Suggestion], onChoose: @escaping (Int) -> Void) {
        self.init(suggestions.map { Text($0) }, onChoose: onChoose)
    }

    /// Creates a row of suggestions from localized string resources, such as a package's own templates.
    @_disfavoredOverload
    public init(_ suggestions: [LocalizedStringResource], onChoose: @escaping (Int) -> Void) {
        self.init(suggestions.map { Text($0) }, onChoose: onChoose)
    }

    /// Creates a row of suggestions from localized strings in the app's main bundle.
    public init(_ suggestions: [LocalizedStringKey], onChoose: @escaping (Int) -> Void) {
        self.init(suggestions.map { Text($0) }, onChoose: onChoose)
    }

    /// Creates a row of suggestions from `Text`s you have formatted or styled.
    ///
    /// - Parameters:
    ///   - suggestions: The suggestions' words, in order.
    ///   - onChoose: What choosing one does, given its place in `suggestions`, from 0.
    public init(_ suggestions: [Text], onChoose: @escaping (Int) -> Void) {
        self.suggestions = suggestions
        self.onChoose = onChoose
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log
    @State private var choices = 0

    /// The row.
    public var body: some View {
        let tokens = theme.components.suggestionChips
        if !suggestions.isEmpty {
            ScrollView(.horizontal) {
                HStack(spacing: TokenSafety.spacing(tokens.spacing, in: theme, standard: theme.spacing.small)) {
                    ForEach(suggestions.indices, id: \.self) { index in
                        Button {
                            choices += 1
                            SuggestionChipsLook.choose(
                                index,
                                events: SuggestionChipsEvents(log: log),
                                onChoose: onChoose
                            )
                        } label: {
                            ChipButtonLabel(title: suggestions[index], systemImage: tokens.symbol)
                        }
                        .buttonStyle(MarkButtonStyle(focusShape: ChipToggle.focusShape(in: theme)))
                        .viewAccessibility(SuggestionChipsLook.chipAccessibility(suggestions[index]))
                    }
                }
                .padding(.vertical, theme.spacing.xxSmall)
            }
            .scrollIndicators(.hidden)
            .viewAccessibility(SuggestionChipsLook.accessibility)
            .haptic(.selection, trigger: choices)
            .onAppear {
                SuggestionChipsEvents(log: log).shown(count: suggestions.count)
            }
            // New suggestions, even as many as before, as smart replies change after each message.
            .onChange(of: suggestions) { _, shown in
                SuggestionChipsEvents(log: log).shown(count: shown.count)
            }
        }
    }
}

/// What suggestion chips say to VoiceOver, and what choosing one does.
enum SuggestionChipsLook {
    /// What VoiceOver hears of the row: a group named "Suggestions", whose buttons keep their own names.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .container, label: .words(.kit(suggestionsWords)))
    }

    /// What VoiceOver hears of a suggestion's button: its words, as the system reads a button; Voice Control answers
    /// to them.
    static func chipAccessibility(_ suggestion: Text) -> ViewAccessibility {
        ViewAccessibility(label: .words(.given(suggestion)), inputLabels: [.given(suggestion)])
    }

    /// Writes that the suggestion at `index` was chosen to `events`, never its words, then tells the app.
    static func choose(_ index: Int, events: SuggestionChipsEvents, onChoose: (Int) -> Void) {
        events.chosen(index: index)
        onChoose(index)
    }

    /// "Suggestions": the name of the row.
    static var suggestionsWords: LocalizedStringResource {
        LocalizedStringResource(
            "Suggestions",
            bundle: #bundle,
            comment: """
                VoiceOver's name for a row of tappable suggestions, such as quick replies in a chat or first messages \
                to send to a match.
                """
        )
    }
}

/// What suggestion chips write to the log, under "ui.suggestion-chips": how many show, and the place of the one
/// chosen. Never the words.
struct SuggestionChipsEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.suggestion-chips"

    /// Events written to `log`, under the row's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The row shows `count` suggestions, as it appears or they change.
    func shown(count: Int) {
        log.debug("shown count=\(count)")
    }

    /// A person chose the suggestion at `index`.
    func chosen(index: Int) {
        log.info("chosen index=\(index)")
    }
}

#Preview("Suggestion chips") {
    ThemesPreview {
        SuggestionChips(["Is this still available?", "Can you do less?", "Where can we meet?"]) { _ in }
            .frame(width: 280)
        SuggestionChips(["Two truths and a lie?", "Best trip you've taken?"]) { _ in }
            .componentTokens(\.suggestionChips, SuggestionChipsTokens(symbol: "sparkles"))
            .frame(width: 280)
    }
}
