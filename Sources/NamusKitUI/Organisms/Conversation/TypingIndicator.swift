import NamusKitCore
import SwiftUI

/// Someone is typing: three moving dots in an incoming bubble at the end of a timeline, on the writer's side, with
/// their avatar beside it in a group.
///
/// ```swift
/// if contact.isTyping {
///     TypingIndicator("\(contact.name) is typing")
/// }
/// TypingIndicator("Ada is typing", author: "Ada Lovelace", image: photo)  // in a group
/// ```
///
/// - States: shown while someone types, which the app knows, and gone when they stop; with an avatar in a group. It
///   comes in and goes in the theme's motion, and its dots stand still where motion is reduced.
///
/// VoiceOver reads it as one element, by the words the app gives, such as "Ada is typing", and announces them once,
/// when it appears, so someone who can't see it hears that a reply is coming. A literal or an interpolation is a
/// localized string resource from the app's main bundle, which the kit speaks; so are a resource and a string. Words
/// given as a `LocalizedStringKey` or a `Text` can't be read back: they're read when people reach it, but not
/// announced, so pass a `Text` only to keep it quiet. It writes to the log under "ui.typing-indicator", at debug, when
/// it's shown and hidden, and when it's announced: never who is typing.
///
/// Don't show it for someone who has turned typing off or isn't in the conversation, and don't leave it showing: the
/// app hides it when the writer stops.
///
/// - Made of: ``TypingDots`` in a ``BubbleShape`` on the theme's incoming bubble surface, and an ``Avatar`` in a group.
/// - Used by: an app's conversation timelines.
public struct TypingIndicator: View {
    private let label: Text
    private let spokenLabel: SpokenTitle?
    private let author: String?
    private let image: Image?
    private let colorSeed: String?

    /// Creates a typing indicator named by a localized string resource, which VoiceOver announces as it appears: a
    /// literal or an interpolation from the app's main bundle, or a resource from a package's own bundle.
    ///
    /// - Parameters:
    ///   - labelResource: Who is typing, in words, such as "Ada is typing".
    ///   - author: The writer's name, for the avatar beside the bubble in a group; nil, the default, for none.
    ///   - image: The writer's photo, already loaded; their initials show without one.
    ///   - colorSeed: What picks the avatar's colour; the name by default.
    public init(
        _ labelResource: LocalizedStringResource,
        author: String? = nil,
        image: Image? = nil,
        colorSeed: String? = nil
    ) {
        self.init(
            label: Text(labelResource),
            spoken: .resource(labelResource),
            author: author,
            image: image,
            colorSeed: colorSeed
        )
    }

    /// Creates a typing indicator named by a localized string key from the app's main bundle, which VoiceOver reads
    /// but doesn't announce, since the kit can't read a key back.
    @_disfavoredOverload
    public init(
        _ labelKey: LocalizedStringKey,
        author: String? = nil,
        image: Image? = nil,
        colorSeed: String? = nil
    ) {
        self.init(label: Text(labelKey), spoken: nil, author: author, image: image, colorSeed: colorSeed)
    }

    /// Creates a typing indicator named by a string, which VoiceOver announces as it appears.
    @_disfavoredOverload
    public init<Label: StringProtocol>(
        _ label: Label,
        author: String? = nil,
        image: Image? = nil,
        colorSeed: String? = nil
    ) {
        self.init(
            label: Text(label),
            spoken: .plain(String(label)),
            author: author,
            image: image,
            colorSeed: colorSeed
        )
    }

    /// Creates a typing indicator named by a `Text`, which VoiceOver reads but doesn't announce: the way to keep it
    /// quiet.
    ///
    /// - Parameters:
    ///   - label: Who is typing, in words, such as "Ada is typing".
    ///   - author: The writer's name, for the avatar beside the bubble in a group; nil, the default, for none.
    ///   - image: The writer's photo, already loaded; their initials show without one.
    ///   - colorSeed: What picks the avatar's colour; the name by default.
    public init(_ label: Text, author: String? = nil, image: Image? = nil, colorSeed: String? = nil) {
        self.init(label: label, spoken: nil, author: author, image: image, colorSeed: colorSeed)
    }

    private init(label: Text, spoken: SpokenTitle?, author: String?, image: Image?, colorSeed: String?) {
        self.label = label
        spokenLabel = spoken
        self.author = author
        self.image = image
        self.colorSeed = colorSeed
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var hasAnnounced = false

    /// Whether VoiceOver announces its words as it appears: words given as a resource, a literal or a string.
    var speaksLabel: Bool {
        spokenLabel != nil
    }

    /// The indicator.
    public var body: some View {
        let tokens = theme.components.typingIndicator
        let shape = BubbleShape(side: .leading, run: .alone, in: theme)
        HStack(alignment: .bottom, spacing: theme.spacing.xSmall) {
            if let author {
                Avatar(author, image: image, colorSeed: colorSeed, size: tokens.resolvedAvatarSize)
            }
            TypingDots()
                .padding(tokens.padding(in: theme))
                .padding(.leading, shape.tailWidth)
                .surface(.incomingBubble, in: shape)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .viewAccessibility(TypingIndicatorLook.accessibility(label: label))
        .motionTransition(.opacity.combined(with: .scale(0.8, anchor: .bottomLeading)))
        .onAppear(perform: appeared)
        .onDisappear {
            TypingIndicatorEvents(log: log).hidden()
        }
    }

    /// Writes that it's shown, and announces its words the first time it appears, where the kit can speak them.
    private func appeared() {
        let events = TypingIndicatorEvents(log: log)
        events.shown()
        guard !hasAnnounced else { return }
        hasAnnounced = true
        guard let words = TypingIndicatorLook.announcement(spokenLabel, in: locale) else { return }
        events.announced()
        announcer.announce(words)
    }
}

/// What VoiceOver hears of a typing indicator: pure value code, which writes nothing to the log.
enum TypingIndicatorLook {
    /// One element, read by the app's words: the dots and the avatar are left out, since the words say who is typing.
    static func accessibility(label: Text) -> ViewAccessibility {
        ViewAccessibility(element: .ignoringParts, label: .words(.given(label)))
    }

    /// The words to announce as it appears, in `locale`: the app's words where they were given as a string or a
    /// resource; nil where they were given as a key or a `Text`, which the kit can't read back.
    static func announcement(_ spoken: SpokenTitle?, in locale: Locale) -> String? {
        spoken.map { $0.resolved(in: locale) }
    }
}

/// What a typing indicator writes to the log, under "ui.typing-indicator": when it's shown, hidden and announced.
/// Never who is typing.
struct TypingIndicatorEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.typing-indicator"

    /// Events written to `log`, under the typing indicator's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The indicator appeared.
    func shown() {
        log.debug("shown")
    }

    /// The indicator went.
    func hidden() {
        log.debug("hidden")
    }

    /// The indicator announced its words to VoiceOver.
    func announced() {
        log.debug("announced")
    }
}

#Preview("Typing indicator") {
    ThemesPreview {
        TypingIndicator(String("Ada is typing"))
        TypingIndicator(String("Ada is typing"), author: "Ada Lovelace")
        TypingIndicator(String("Ada is typing"))
            .forcingAccessibility(.reducesMotion)
    }
}
