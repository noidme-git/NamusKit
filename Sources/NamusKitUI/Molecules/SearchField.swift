import NamusKitCore
import SwiftUI

/// A search field in the content of a screen, such as above a list of brands in a filter, rather than in the
/// navigation bar: a magnifying glass, the words people type, and a button that clears them.
///
/// It's laid out and drawn as the kit's fields are, on the theme's ``SurfaceRole/field`` surface, its edge the accent's
/// while focused. The magnifying glass sits at the leading edge and the clear button, the kit's borderless
/// ``IconButton``, at the trailing one, shown only while there are words to clear; clearing keeps the field focused, so
/// people can type again. While the app is searching (`isSubmitting`), a ring turns in place of the clear button.
/// Return submits, and the keyboard's return key says "Search". The symbols come from ``SearchFieldTokens``. Where the
/// app gives its own focus, `isFocused`, it can put the keyboard in the field, as a find bar does when it opens, and
/// read whether it's there.
///
/// ```swift
/// SearchField("Search brands", text: $query) {
///     results = brands.matching(query)
/// }
///
/// SearchField(LocalizedStringResource("Search", bundle: #bundle), text: $query, isSubmitting: isSearching) {
///     Task { await search(query) }
/// }
///
/// @FocusState private var isSearching: Bool
/// SearchField("Search brands", text: $query, isFocused: $isSearching)
///     .onAppear { isSearching = true }
/// ```
///
/// Use it where the search belongs to part of a screen. For a whole screen's search, use SwiftUI's `searchable`, which
/// puts the field where the platform expects it.
///
/// Give it the app's buttons, such as a microphone and a camera, as ``Accessory`` values: at most two sit inside its
/// trailing edge, after the clear button, and move under the field at the accessibility text sizes, so it keeps its
/// width for the words. One the app can't run now, such as while its permission is denied, is dimmed, with the app's
/// reason under the field. The button form looks like the field and opens the app's search, for a home or results
/// screen's header: `SearchField("Search products") { isSearching = true }`. Pressed, it dims, and under a keyboard it
/// shows the theme's focus ring, as every kit control does. Given several prompts, such as the app's suggestions, they
/// take turns in the empty field or on the button form, a slow cross-fade apart, and stay on the first while the field
/// is focused, under Reduce Motion and while VoiceOver runs, which reads only the first.
///
/// VoiceOver reads the field as a search field, by its prompt, with the words typed as its value; the clear button is
/// "Clear Text", which Voice Control also answers to as "Clear". A turning ring reads "In progress", and VoiceOver
/// announces "In progress" as the app starts searching, since the ring takes the clear button's place unasked.
/// Each accessory reads by its name after the field, then the app's reason while it's dimmed. The button form reads
/// "Search", as a button, with the prompt as its value, then its accessories.
///
/// It writes to the log under "ui.search-field": at debug when it gains or loses focus and when the app starts or
/// stops searching, and at info when a person submits, with how many characters the search has, clears it, taps an
/// accessory, with its place among them, or opens the search from the button form. A dimmed accessory's reason is
/// written as it shows, under "ui.disabled-reason". Never the words, an accessory's name or its reason.
///
/// Don't use it for a field that isn't a search, such as a name: that's a text field with `fieldSurface`. Don't give it
/// a prompt that's the only label of something else on the screen: the prompt goes when people type.
///
/// - Made of: a `TextField` laid out as a field, an ``Icon`` before it, and an ``IconButton`` to clear it, or a
///   `ProgressView` in ``RingProgressViewStyle`` while the app searches; the app's accessories as ``IconButton``s
///   after it, and their reasons as ``SwiftUI/View/disabledReason(_:)`` writes them; for the button form, a `Button`
///   showing the ``Icon`` and the prompt on the field's surface.
/// - Used by: ``FindBar``,
///   ``SearchTemplate``, in place of the system's field,
///   ``OptionSearchList``, ``PeoplePicker``, and an app's filters, pickers and lists that search a part of a
///   screen.
public struct SearchField: View {
    private let prompt: Text
    private let text: Binding<String>
    private let isSubmitting: Bool
    private let appFocus: FocusState<Bool>.Binding?
    private let accessories: [Accessory]
    private let onSubmit: () -> Void
    /// What a tap does, for the button form, which opens the app's search; nil for a field people type in.
    var opensSearch: (() -> Void)?
    /// The prompts that take turns while the field is empty; nil for one prompt, which the text field shows.
    var rotation: SearchFieldRotation?

    /// Creates a search field prompted by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - promptKey: What the field searches, shown until people type, such as "Search brands".
    ///   - text: The words people type.
    ///   - isSubmitting: Whether the app is searching for what was submitted; false by default.
    ///   - isFocused: The app's focus for the field, which puts the keyboard in it when set and says whether it's
    ///     there; nil, the default, for the field's own.
    ///   - accessories: The app's buttons after the clear button, such as a microphone and a camera; at most two show.
    ///     None by default.
    ///   - onSubmit: What submitting the words does.
    public init(
        _ promptKey: LocalizedStringKey,
        text: Binding<String>,
        isSubmitting: Bool = false,
        isFocused: FocusState<Bool>.Binding? = nil,
        accessories: [Accessory] = [],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            Text(promptKey),
            text: text,
            isSubmitting: isSubmitting,
            isFocused: isFocused,
            accessories: accessories,
            onSubmit: onSubmit
        )
    }

    /// Creates a search field prompted by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ promptResource: LocalizedStringResource,
        text: Binding<String>,
        isSubmitting: Bool = false,
        isFocused: FocusState<Bool>.Binding? = nil,
        accessories: [Accessory] = [],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            Text(promptResource),
            text: text,
            isSubmitting: isSubmitting,
            isFocused: isFocused,
            accessories: accessories,
            onSubmit: onSubmit
        )
    }

    /// Creates a search field prompted by a string shown as it is.
    @_disfavoredOverload
    public init<Prompt: StringProtocol>(
        _ prompt: Prompt,
        text: Binding<String>,
        isSubmitting: Bool = false,
        isFocused: FocusState<Bool>.Binding? = nil,
        accessories: [Accessory] = [],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            Text(prompt),
            text: text,
            isSubmitting: isSubmitting,
            isFocused: isFocused,
            accessories: accessories,
            onSubmit: onSubmit
        )
    }

    /// Creates a search field prompted by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - prompt: What the field searches, shown until people type.
    ///   - text: The words people type.
    ///   - isSubmitting: Whether the app is searching for what was submitted; false by default.
    ///   - isFocused: The app's focus for the field, which puts the keyboard in it when set and says whether it's
    ///     there; nil, the default, for the field's own.
    ///   - accessories: The app's buttons after the clear button, such as a microphone and a camera; at most two show.
    ///     None by default.
    ///   - onSubmit: What submitting the words does.
    public init(
        _ prompt: Text,
        text: Binding<String>,
        isSubmitting: Bool = false,
        isFocused: FocusState<Bool>.Binding? = nil,
        accessories: [Accessory] = [],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.prompt = prompt
        self.text = text
        self.isSubmitting = isSubmitting
        appFocus = isFocused
        self.accessories = accessories
        self.onSubmit = onSubmit
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @FocusState private var ownFocus: Bool

    /// The field's focus: the app's, where it gave one, else the field's own.
    private var isFocused: FocusState<Bool>.Binding {
        appFocus ?? $ownFocus
    }

    /// The search field, with the app's accessories, or, for the button form, a button that looks like it.
    public var body: some View {
        if let opensSearch {
            SearchFieldButton(prompt: prompt, rotation: rotation, accessories: accessories, action: opensSearch)
        } else {
            SearchFieldColumn(accessories: accessories) {
                field
            }
        }
    }

    /// The field: the magnifying glass, the words, the clear button or the ring, and the accessories after them.
    @ViewBuilder
    private var field: some View {
        let tokens = theme.components.searchField
        HStack(spacing: theme.spacing.small) {
            Icon(systemImage: tokens.searchSymbol ?? SearchFieldLook.searchSymbol)
            TextField(text: text, prompt: SearchFieldLook.fieldPrompt(prompt, rotation: rotation)) {
                prompt
            }
            .textFieldStyle(.plain)
            .focused(isFocused)
            .submitLabel(.search)
            .autocorrectionDisabled()
            .onSubmit {
                SearchFieldLook.submit(text.wrappedValue, events: SearchFieldEvents(log: log), onSubmit: onSubmit)
            }
            .viewAccessibility(SearchFieldLook.fieldAccessibility)
            .overlay(alignment: .leading) {
                SearchFieldRotatingPrompt(
                    rotation: rotation,
                    isShown: text.wrappedValue.isEmpty,
                    isFocused: isFocused.wrappedValue
                )
            }
            trailing(tokens: tokens)
            SearchFieldAccessories(accessories: accessories, placement: .inside)
        }
        .fieldLayout(isFocused: isFocused.wrappedValue, isInvalid: false)
        .onChange(of: isFocused.wrappedValue) { _, isFocused in
            SearchFieldEvents(log: log).focusChanged(isFocused: isFocused)
        }
        .onChange(of: isSubmitting) { _, isSubmitting in
            SearchFieldLook.submittingChanged(
                isSubmitting,
                events: SearchFieldEvents(log: log),
                locale: locale,
                announcer: announcer
            )
        }
    }

    /// The ring while the app searches, else the clear button while there are words.
    @ViewBuilder
    private func trailing(tokens: SearchFieldTokens) -> some View {
        switch SearchFieldLook.trailing(text: text.wrappedValue, isSubmitting: isSubmitting) {
        case .progress:
            ProgressView()
                .progressViewStyle(.ring)
                .controlSize(.mini)
        case .clear:
            IconButton(
                title: SearchFieldLook.clearName,
                otherNames: [SearchFieldLook.otherClearName],
                systemImage: tokens.clearSymbol ?? SearchFieldLook.clearSymbol,
                style: .borderless(.accent),
                role: nil
            ) {
                SearchFieldLook.clear(text, events: SearchFieldEvents(log: log))
                isFocused.wrappedValue = true
            }
            .controlSize(.small)
        case .none:
            EmptyView()
        }
    }
}

/// What a search field shows, what VoiceOver hears of it, and what submitting and clearing do.
enum SearchFieldLook {
    /// The symbol before the words, unless the tokens give another.
    static let searchSymbol = "magnifyingglass"
    /// The clear button's symbol, unless the tokens give another.
    static let clearSymbol = "xmark.circle.fill"

    /// What VoiceOver hears of the text field: a search field, by its prompt, with the words typed as its value, as
    /// the system reads a text field.
    static let fieldAccessibility = ViewAccessibility(traits: .isSearchField)

    /// What sits at the trailing edge.
    enum Trailing: Equatable {
        /// A turning ring: the app is searching.
        case progress
        /// The button that clears the words.
        case clear
        /// Nothing: there are no words to clear.
        case none
    }

    /// What sits at the trailing edge of a field holding `text`: the ring while the app searches, the clear button
    /// while there are words, else nothing.
    static func trailing(text: String, isSubmitting: Bool) -> Trailing {
        if isSubmitting {
            .progress
        } else if text.isEmpty {
            .none
        } else {
            .clear
        }
    }

    /// "Clear Text": the clear button's name.
    static var clearName: Text {
        Text("Clear Text", bundle: #bundle, comment: "The spoken name of the X button that empties a search field.")
    }

    /// "Clear": another name Voice Control answers to for the clear button.
    static var otherClearName: Text {
        Text(KitWords.clear)
    }

    /// What submitting `text` does: writes how many characters it has to `events`, then runs `onSubmit`.
    static func submit(_ text: String, events: SearchFieldEvents, onSubmit: () -> Void) {
        events.submitted(length: text.count)
        onSubmit()
    }

    /// The app started or stopped searching: written to `events`, and announced in `locale` through `announcer` as it
    /// starts, since the ring then takes the clear button's place.
    @MainActor
    static func submittingChanged(
        _ isSubmitting: Bool,
        events: SearchFieldEvents,
        locale: Locale,
        announcer: Announcer
    ) {
        events.submittingChanged(isSubmitting: isSubmitting)
        guard isSubmitting else { return }
        InProgressAnnouncement.announce(in: locale, through: announcer)
    }

    /// What the clear button does: writes it to `events`, then empties `text`.
    static func clear(_ text: Binding<String>, events: SearchFieldEvents) {
        events.cleared()
        text.wrappedValue = ""
    }
}

/// What a search field writes to the log, under "ui.search-field": its focus, the app searching, a person submitting,
/// with how many characters, clearing it, tapping an accessory, with its place, and opening the search from the button
/// form. Never the words.
struct SearchFieldEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.search-field"

    /// Events written to `log`, under the search field's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The field gained or lost focus.
    func focusChanged(isFocused: Bool) {
        log.debug("focusChanged isFocused=\(isFocused)")
    }

    /// The app started or stopped searching for what was submitted.
    func submittingChanged(isSubmitting: Bool) {
        log.debug("submitting isSubmitting=\(isSubmitting)")
    }

    /// A person submitted a search `length` characters long.
    func submitted(length: Int) {
        log.info("submitted length=\(length)")
    }

    /// A person cleared the words.
    func cleared() {
        log.info("cleared")
    }

    /// A person tapped the accessory at `index` among the field's.
    func accessoryTapped(index: Int) {
        log.info("accessoryTapped index=\(index)")
    }

    /// A person tapped the button form, which opens the app's search.
    func opened() {
        log.info("opened")
    }
}

#Preview("Search field") {
    ThemesPreview {
        VStack {
            SearchField(String("Search brands"), text: .constant(""))
            SearchField(String("Search brands"), text: .constant("Red shoes"))
            SearchField(String("Search brands"), text: .constant("Red shoes"), isSubmitting: true)
        }
        .frame(width: 260)
    }
}
