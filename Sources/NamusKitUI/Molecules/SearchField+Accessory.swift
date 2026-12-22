import NamusKitCore
import SwiftUI

extension SearchField {
    /// A button of the app's inside a search field's trailing edge, such as a microphone or a camera that searches by
    /// voice or by a picture: a symbol, named for VoiceOver, Voice Control and pointer tooltips.
    ///
    /// ```swift
    /// SearchField("Search products", text: $query, accessories: [
    ///     SearchField.Accessory("Search by voice", systemImage: "mic", disabledReason: micReason) { listen() },
    ///     SearchField.Accessory("Search by photo", systemImage: "camera") { scan() }
    /// ])
    /// ```
    ///
    /// The field draws each as a borderless ``IconButton`` after its clear button, at most two, each with a symbol of
    /// its own: the field knows them apart by their symbols. While the app can't run one, such as while its permission
    /// is denied, give the reason in `disabledReason`: the button is dimmed, does nothing, VoiceOver reads the reason
    /// after its name, and a pointer's tooltip shows it after the name. The field's log writes a tap with the button's
    /// place among them, never its name.
    public struct Accessory: Sendable {
        /// The button's name, which VoiceOver reads and Voice Control answers to.
        let title: Text
        /// The SF Symbol the button shows.
        let systemImage: String
        /// Why the app can't run it now, such as its permission being denied, which dims it; nil while it can.
        let disabledReason: Text?
        /// What tapping it does.
        let perform: @MainActor () -> Void

        /// What the field knows the button by as the accessories change: its symbol, not its place, so a button keeps
        /// its focus and its press as another comes or goes before it.
        var id: String {
            systemImage
        }

        /// Creates an accessory named by a localized string from the app's main bundle.
        public init(
            _ titleKey: LocalizedStringKey,
            systemImage: String,
            disabledReason: Text? = nil,
            perform: @escaping @MainActor () -> Void
        ) {
            self.init(Text(titleKey), systemImage: systemImage, disabledReason: disabledReason, perform: perform)
        }

        /// Creates an accessory named by a localized string resource, such as one from a package's own bundle.
        @_disfavoredOverload
        public init(
            _ titleResource: LocalizedStringResource,
            systemImage: String,
            disabledReason: Text? = nil,
            perform: @escaping @MainActor () -> Void
        ) {
            self.init(Text(titleResource), systemImage: systemImage, disabledReason: disabledReason, perform: perform)
        }

        /// Creates an accessory named by a string shown as it is.
        @_disfavoredOverload
        public init<Title: StringProtocol>(
            _ title: Title,
            systemImage: String,
            disabledReason: Text? = nil,
            perform: @escaping @MainActor () -> Void
        ) {
            self.init(Text(title), systemImage: systemImage, disabledReason: disabledReason, perform: perform)
        }

        /// Creates an accessory named by a `Text`, such as a formatted one.
        ///
        /// - Parameters:
        ///   - title: The button's name, for VoiceOver, Voice Control and pointer tooltips.
        ///   - systemImage: The SF Symbol to show.
        ///   - disabledReason: Why the app can't run it now, such as its permission being denied, which dims it, which
        ///     VoiceOver reads after its name and which a pointer's tooltip shows; nil, the default, while it can.
        ///   - perform: What tapping it does.
        public init(
            _ title: Text,
            systemImage: String,
            disabledReason: Text? = nil,
            perform: @escaping @MainActor () -> Void
        ) {
            self.title = title
            self.systemImage = systemImage
            self.disabledReason = disabledReason
            self.perform = perform
        }
    }

    /// Creates a search field prompted by a localized string from the app's main bundle, with the app's buttons inside
    /// its trailing edge.
    ///
    /// - Parameters:
    ///   - promptKey: What the field searches, shown until people type, such as "Search products".
    ///   - text: The words people type.
    ///   - isSubmitting: Whether the app is searching for what was submitted; false by default.
    ///   - accessories: The app's buttons after the clear button, such as a microphone and a camera; at most two show.
    ///   - onSubmit: What submitting the words does.
    public init(
        _ promptKey: LocalizedStringKey,
        text: Binding<String>,
        isSubmitting: Bool = false,
        accessories: [Accessory],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(Text(promptKey), text: text, isSubmitting: isSubmitting, accessories: accessories, onSubmit: onSubmit)
    }

    /// Creates a search field prompted by a localized string resource, with the app's buttons inside its trailing edge.
    @_disfavoredOverload
    public init(
        _ promptResource: LocalizedStringResource,
        text: Binding<String>,
        isSubmitting: Bool = false,
        accessories: [Accessory],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(
            Text(promptResource), text: text, isSubmitting: isSubmitting, accessories: accessories, onSubmit: onSubmit
        )
    }

    /// Creates a search field prompted by a string shown as it is, with the app's buttons inside its trailing edge.
    @_disfavoredOverload
    public init<Prompt: StringProtocol>(
        _ prompt: Prompt,
        text: Binding<String>,
        isSubmitting: Bool = false,
        accessories: [Accessory],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(Text(prompt), text: text, isSubmitting: isSubmitting, accessories: accessories, onSubmit: onSubmit)
    }

    /// Creates a search field prompted by a `Text`, with the app's buttons inside its trailing edge.
    ///
    /// - Parameters:
    ///   - prompt: What the field searches, shown until people type.
    ///   - text: The words people type.
    ///   - isSubmitting: Whether the app is searching for what was submitted; false by default.
    ///   - accessories: The app's buttons after the clear button, such as a microphone and a camera; at most two show.
    ///   - onSubmit: What submitting the words does.
    public init(
        _ prompt: Text,
        text: Binding<String>,
        isSubmitting: Bool = false,
        accessories: [Accessory],
        onSubmit: @escaping () -> Void = {}
    ) {
        self.init(prompt, text: text, isSubmitting: isSubmitting, onSubmit: onSubmit)
        self.accessories = accessories
    }
}

/// A search field's accessories, as borderless icon buttons: inside the field's trailing edge, after its clear button,
/// or in a row under the field at the accessibility text sizes, where the field keeps its width for the words. The
/// field draws one of each placement; the theme's text size decides which shows.
struct SearchFieldAccessories: View {
    /// Where a search field's accessories are drawn.
    enum Placement {
        /// Inside the field's trailing edge, after the clear button.
        case inside
        /// In a row under the field.
        case under

        /// Whether the accessories show here where layouts that sit side by side stack (`stacksContent`), as they do
        /// at the accessibility text sizes.
        func shows(stacksContent: Bool) -> Bool {
            switch self {
            case .inside: !stacksContent
            case .under: stacksContent
            }
        }
    }

    let accessories: [SearchField.Accessory]
    let placement: Placement

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        let shown = SearchFieldLook.shownAccessories(accessories)
        if !shown.isEmpty, placement.shows(stacksContent: theme.stacksContent) {
            HStack(spacing: theme.spacing.small) {
                ForEach(Array(shown.enumerated()), id: \.element.id) { index, accessory in
                    IconButton(
                        title: accessory.title,
                        systemImage: accessory.systemImage,
                        style: .borderless(.accent),
                        role: nil,
                        tooltip: SearchFieldLook.tooltip(title: accessory.title, reason: accessory.disabledReason)
                    ) {
                        SearchFieldLook.tapAccessory(at: index, events: SearchFieldEvents(log: log), accessory.perform)
                    }
                    .controlSize(.small)
                    .disabled(accessory.disabledReason != nil)
                    .viewAccessibility(SearchFieldLook.reasonAccessibility(accessory.disabledReason))
                }
            }
        }
    }
}

extension SearchFieldLook {
    /// The most accessories a field shows.
    static let accessoryLimit = 2

    /// The accessories a field shows of `accessories`: the first two.
    static func shownAccessories(_ accessories: [SearchField.Accessory]) -> [SearchField.Accessory] {
        Array(accessories.prefix(accessoryLimit))
    }

    /// What VoiceOver hears of an accessory besides its name: why the app can't run it, after the name and "dimmed";
    /// nothing while it can.
    static func reasonAccessibility(_ reason: Text?) -> ViewAccessibility {
        ViewAccessibility(hint: reason.map(ViewAccessibility.Words.given))
    }

    /// What a pointer's tooltip shows of an accessory named `title`: its name, then why the app can't run it, where it
    /// can't, with the language's comma between them; nil while it can, so the button shows its name alone.
    static func tooltip(title: Text, reason: Text?) -> Text? {
        reason.flatMap { SpokenList.joined([title, $0]) }
    }

    /// What tapping the accessory at `index` does: writes its place to `events`, then runs `perform`.
    @MainActor
    static func tapAccessory(at index: Int, events: SearchFieldEvents, _ perform: @MainActor () -> Void) {
        events.accessoryTapped(index: index)
        perform()
    }
}
