import NamusKitCore
import SwiftUI

extension SearchField {
    /// Creates a button that looks like a search field and opens the app's search, prompted by a localized string from
    /// the app's main bundle: for the header of a home or results screen, where the search itself is a page of its own.
    ///
    /// ```swift
    /// SearchField("Search for milk, bread and more") { isSearching = true }
    /// ```
    ///
    /// - Parameters:
    ///   - promptKey: What the search finds, shown in the button, such as "Search products".
    ///   - accessories: The app's buttons inside its trailing edge, such as a camera; at most two show. None by
    ///     default.
    ///   - action: What a tap does: open the app's search.
    public init(_ promptKey: LocalizedStringKey, accessories: [Accessory] = [], action: @escaping () -> Void) {
        self.init(Text(promptKey), accessories: accessories, action: action)
    }

    /// Creates a button that looks like a search field and opens the app's search, prompted by a localized string
    /// resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ promptResource: LocalizedStringResource,
        accessories: [Accessory] = [],
        action: @escaping () -> Void
    ) {
        self.init(Text(promptResource), accessories: accessories, action: action)
    }

    /// Creates a button that looks like a search field and opens the app's search, prompted by a string shown as it is.
    @_disfavoredOverload
    public init<Prompt: StringProtocol>(
        _ prompt: Prompt,
        accessories: [Accessory] = [],
        action: @escaping () -> Void
    ) {
        self.init(Text(prompt), accessories: accessories, action: action)
    }

    /// Creates a button that looks like a search field and opens the app's search, prompted by a `Text`.
    ///
    /// - Parameters:
    ///   - prompt: What the search finds, shown in the button.
    ///   - accessories: The app's buttons inside its trailing edge, such as a camera; at most two show. None by
    ///     default.
    ///   - action: What a tap does: open the app's search.
    public init(_ prompt: Text, accessories: [Accessory] = [], action: @escaping () -> Void) {
        // The button form types nothing: the words stay empty, and a tap opens the app's search instead.
        self.init(prompt, text: .constant(""), accessories: accessories)
        opensSearch = action
    }

    /// Creates a button that looks like a search field and opens the app's search, its prompts taking turns while it
    /// shows, such as "Search for chairs", then "Search for lamps".
    ///
    /// ```swift
    /// SearchField(prompts: suggestions.map { Text("Search for \($0)") }) { isSearching = true }
    /// ```
    ///
    /// The prompts change every `interval`, a slow cross-fade apart, from the first as the button appears, as the
    /// field's do. They stay on the first under Reduce Motion or where the theme's motion is reduced, and while
    /// VoiceOver runs, which reads "Search", a button, with the first as its value. One prompt is shown plain, and none
    /// reads "Search".
    ///
    /// - Parameters:
    ///   - prompts: What the search finds, in the order they take turns, such as the app's suggestions.
    ///   - interval: How long each prompt shows; four seconds by default, and never under one.
    ///   - accessories: The app's buttons inside its trailing edge, such as a camera; at most two show. None by
    ///     default.
    ///   - action: What a tap does: open the app's search.
    public init(
        prompts: [Text],
        interval: Duration = .seconds(4),
        accessories: [Accessory] = [],
        action: @escaping () -> Void
    ) {
        self.init(SearchFieldLook.spokenPrompt(prompts), accessories: accessories, action: action)
        rotation = SearchFieldRotation(prompts: prompts, interval: interval)
    }
}

/// The search field's button form: the field's surface, with the magnifying glass and the prompt as one button that
/// opens the app's search, and the app's accessories after it, inside the field, or under it at the accessibility text
/// sizes, with the reason any is dimmed under it. Its prompts take turns where it has several (`rotation`), as the
/// field's do. Pressed, the button dims, and under a keyboard it shows the theme's focus ring in the field's shape, as
/// every kit control does.
struct SearchFieldButton: View {
    let prompt: Text
    let rotation: SearchFieldRotation?
    let accessories: [SearchField.Accessory]
    let action: () -> Void

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.isEnabled) private var isEnabled
    @EnvironmentLog private var log

    var body: some View {
        let tokens = theme.components.searchField
        let isEnabled = isEnabled
        let accessibility = SearchFieldLook.buttonAccessibility(prompt: prompt)
        SearchFieldColumn(accessories: accessories) {
            HStack(spacing: theme.spacing.small) {
                Button {
                    open()
                } label: {
                    HStack(spacing: theme.spacing.small) {
                        Icon(systemImage: tokens.searchSymbol ?? SearchFieldLook.searchSymbol)
                        SearchFieldPromptLine(prompt: prompt, rotation: rotation, isFocused: false)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .buttonStyle(MarkButtonStyle(focusShape: theme.corners.shape(for: .field)))
                .viewAccessibility(accessibility) { (_: SearchFieldButtonAction) in
                    open(isEnabled: isEnabled)
                }
                SearchFieldAccessories(accessories: accessories, placement: .inside)
            }
            .fieldLayout(isFocused: false, isInvalid: false)
        }
    }

    /// Opens the app's search, unless the button is disabled (`isEnabled` false), which never opens, however it's
    /// asked.
    private func open(isEnabled: Bool = true) {
        guard isEnabled else { return }
        SearchFieldLook.open(events: SearchFieldEvents(log: log), action: action)
    }
}

/// What activating the button form asks for, through VoiceOver, Voice Control or Full Keyboard Access: opening the
/// app's search.
enum SearchFieldButtonAction: Hashable, Sendable {
    /// Open the app's search.
    case open
}

extension SearchFieldLook {
    /// How the kit draws a prompt itself, where no text field shows it: in the body's type and the palette's quieter
    /// text colour, as a placeholder reads.
    static let promptLook = TextLook(.body, coloring: .secondary)

    /// What VoiceOver hears of the button form: "Search", as a button, with the prompt as its value. Activating it, as
    /// VoiceOver's double tap, Voice Control's "Tap" and Full Keyboard Access do, opens the search, as a touch does,
    /// so it's written alike.
    static func buttonAccessibility(prompt: Text) -> ViewAccessibility {
        ViewAccessibility(
            label: .words(.kit(KitWords.search)),
            value: .given(prompt),
            activation: ViewAccessibility.ActionValue(SearchFieldButtonAction.open)
        )
    }

    /// What a tap on the button form does: writes it to `events`, then runs `action`.
    static func open(events: SearchFieldEvents, action: () -> Void) {
        events.opened()
        action()
    }
}
