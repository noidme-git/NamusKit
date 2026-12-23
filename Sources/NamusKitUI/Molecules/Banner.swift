import NamusKitCore
import SwiftUI

/// A message about the state of things, on the theme's card surface in a tone's quiet colours: a title, an optional
/// message under it, and actions.
///
/// Its words follow TipKit's tips: the title says what happened or what to do, in a few words, and the message says
/// more.
///
/// ```swift
/// Banner(
///     "You're offline",
///     message: Text("Messages will send when you're back online."),
///     systemImage: "wifi.slash",
///     tone: .warning,
///     isPresented: $showsOfflineBanner
/// ) {
///     Button("Settings") { openSettings() }
/// }
///
/// Banner("Saved", systemImage: "checkmark.circle", tone: .success)
/// ```
///
/// Given `isPresented`, the banner has a close button that sets it to `false`, and draws nothing while it's `false`;
/// watch the binding to act when people close it. The close button is the kit's borderless ``IconButton`` at the small
/// control size, about 30 points across at the regular density and text size, so it looks, grows and answers taps as
/// the kit's other icon buttons do: it's named "Close" in the kit's own strings, Voice Control answers to "Close" and
/// "Dismiss", and it takes taps over at least ``HitArea/minimumSize``. That's the banner's one close button, not a
/// smaller glyph in the secondary text colour.
///
/// The symbol and the close button are in the tone's text colour and the words in the theme's text colour, all of
/// which read on the tone's surface. The actions are ``TextButtonStyle`` buttons in the tone, so they look, dim when
/// disabled and show the focus ring as the kit's other text buttons do. At accessibility text sizes the symbol, the
/// words and the close button stack, so the words keep the banner's width. VoiceOver reads the banner's title and
/// message as one element, then its actions and the close button.
///
/// A banner announces itself when it's presented: when its `isPresented` turns `true` while its screen shows, so
/// someone who can't see it hears that the connection dropped. A banner titled by a string or a localized string
/// resource has VoiceOver speak its title and leaves VoiceOver where it was; one titled by a `LocalizedStringKey` or a
/// `Text`, whose words the kit can't read back, has VoiceOver move to its title and message and read them. A banner
/// that comes back into view, as a list scrolls or a screen shows again, isn't presented again and stays quiet, and so
/// does one that shows from the start of its screen. For a banner an app shows by adding it rather than with
/// `isPresented`, ask for its first appearance with `.bannerAnnounces(.whenFirstShown)`; where something else on the
/// screen already says it, turn announcing off with `.bannerAnnounces(.never)`.
///
/// The banner writes to the log under "ui.banner": at notice when it appears, when its tone, parts or announcing
/// change and when it goes, at info when people close it, and at debug when it announces itself and how. It writes its
/// tone, which parts it has and when it announces itself, never its words or symbol.
///
/// Under a navigation bar, a banner about the whole screen, such as "You're offline" or "Not in your contacts", takes
/// the bar style, `.bannerStyle(.bar)`: the screen's full width, with no corners, on the theme's ``SurfaceRole/bar``
/// surface rather than a card in the tone, its symbol, actions and close button still in the tone. It reads, logs and
/// announces itself as the card does.
///
/// ```swift
/// ConversationScreen()
///     .safeAreaInset(edge: .top) {
///         Banner("Not in your contacts", systemImage: "person.crop.circle.badge.questionmark", tone: .warning) {
///             Button("Block") { block() }
///             Button("Report") { report() }
///         }
///         .bannerStyle(.bar)
///     }
/// ```
///
/// Don't use it for a message people must answer before going on: that's an alert.
///
/// - Made of: an ``Icon`` in the tone, the title and message, the actions in ``TextButtonStyle``, and an
///   ``IconButton`` to close it, on the theme's card surface in the tone, or its bar surface in the bar style.
/// - Used by: ``SecurityCodeCard``'s warning, ``ShipmentTimeline``'s problem, ``FormTemplate``'s failed save, the
///   offline bar of the templates whose content loads, ``CategoryBrowserTemplate``, ``ConversationTemplate``,
///   ``DetailTemplate``,
///   ``DiscoveryTemplate``, ``FormTemplate``, ``GridTemplate``, ``InfoTemplate``, ``ListTemplate``, ``SearchTemplate``
///   and ``SettingsTemplate``, and an app's screens, above their content, or docked under their navigation bar.
public struct Banner<Actions: View>: View {
    private let title: Text
    private let message: Text?
    private let systemImage: String?
    private let tone: Tone
    private let isPresented: Binding<Bool>?
    private let actions: Actions

    /// Creates a banner titled by a localized string from the app's main bundle.
    public init(
        _ titleKey: LocalizedStringKey,
        message: Text? = nil,
        systemImage: String? = nil,
        tone: Tone = .accent,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(
            Text(titleKey),
            message: message,
            systemImage: systemImage,
            tone: tone,
            isPresented: isPresented,
            actions: actions
        )
    }

    /// Creates a banner titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        message: Text? = nil,
        systemImage: String? = nil,
        tone: Tone = .accent,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(
            Text(titleResource),
            spokenTitle: .resource(titleResource),
            message: message,
            systemImage: systemImage,
            tone: tone,
            isPresented: isPresented,
            actions: actions
        )
    }

    /// Creates a banner titled by a string shown as it is.
    @_disfavoredOverload
    public init<Title: StringProtocol>(
        _ title: Title,
        message: Text? = nil,
        systemImage: String? = nil,
        tone: Tone = .accent,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(
            Text(title),
            spokenTitle: .plain(String(title)),
            message: message,
            systemImage: systemImage,
            tone: tone,
            isPresented: isPresented,
            actions: actions
        )
    }

    /// Creates a banner titled by a `Text` you have formatted or styled.
    ///
    /// - Parameters:
    ///   - title: What happened, or what to do, in a few words.
    ///   - message: More about it, under the title.
    ///   - systemImage: An SF Symbol before the words.
    ///   - tone: The banner's tone: its surface and its symbol's colour.
    ///   - isPresented: Whether the banner shows. Without it, the banner always shows and has no close button.
    ///   - actions: Buttons under the words. None by default.
    public init(
        _ title: Text,
        message: Text? = nil,
        systemImage: String? = nil,
        tone: Tone = .accent,
        isPresented: Binding<Bool>? = nil,
        @ViewBuilder actions: () -> Actions = { EmptyView() }
    ) {
        self.init(
            title,
            spokenTitle: nil,
            message: message,
            systemImage: systemImage,
            tone: tone,
            isPresented: isPresented,
            actions: actions
        )
    }

    /// Creates a banner whose title VoiceOver can speak as `spokenTitle`, or, with none, only read where it's drawn.
    private init(
        _ title: Text,
        spokenTitle: SpokenTitle?,
        message: Text?,
        systemImage: String?,
        tone: Tone,
        isPresented: Binding<Bool>?,
        @ViewBuilder actions: () -> Actions
    ) {
        self.title = title
        self.spokenTitle = spokenTitle
        self.message = message
        self.systemImage = systemImage
        self.tone = tone
        self.isPresented = isPresented
        self.actions = actions()
        _presentation = State(initialValue: BannerPresentation(startsHidden: isPresented?.wrappedValue == false))
    }

    private let spokenTitle: SpokenTitle?

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.bannerAnnouncement) private var announcement
    @Environment(\.bannerStyle) private var style
    @Environment(\.announcer) private var announcer
    @EnvironmentLog private var log
    @State private var presentation: BannerPresentation
    @AccessibilityFocusState private var isReadingWords: Bool

    /// Whether VoiceOver can speak the banner's title without moving to it: it was given as a string or a resource.
    var speaksTitle: Bool {
        spokenTitle != nil
    }

    /// What the log may say about the banner, announcing as `announces` says, where the app's actions hold something
    /// (`holdsActions`): its tone, which parts it has, and when it announces itself.
    func summary(announces: BannerAnnouncement, holdsActions: Bool) -> BannerSummary {
        BannerSummary(
            tone: tone,
            hasMessage: message != nil,
            hasActions: holdsActions,
            isClosable: isPresented != nil,
            announces: announces
        )
    }

    /// The banner, or nothing while it isn't presented.
    public var body: some View {
        if isPresented?.wrappedValue ?? true {
            // The app's actions told by what they hold, so actions filled with an `if` that's false are logged as none.
            SlotReader(actions) { actionParts in
                banner
                    .logsShowing(
                        summary(announces: announcement, holdsActions: !actionParts.isEmpty),
                        as: BannerEvents.self
                    )
            }
            .onAppear(perform: appeared)
            .onDisappear { presentation.disappeared(isPresented: isPresented?.wrappedValue ?? true) }
        }
    }

    /// The banner on its surface: its symbol, its words over the app's actions, and its close button.
    private var banner: some View {
        let layout = theme.sideBySideLayout(
            alignment: .firstTextBaseline,
            spacing: theme.spacing.small,
            stackedSpacing: theme.spacing.small
        )
        return layout {
            if let systemImage {
                Icon(systemImage: systemImage, coloring: .tone(tone))
            }
            VStack(alignment: .leading, spacing: theme.spacing.small) {
                BannerWords(title: title, message: message)
                    .accessibilityFocused($isReadingWords)
                actions
                    .buttonStyle(TextButtonStyle(tone: tone))
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let isPresented {
                BannerCloseButton(isPresented: isPresented, tone: tone)
            }
        }
        .padding(theme.spacing.medium)
        .surface(style.surface(tone: tone), in: style.shape(corners: theme.corners))
        .viewAccessibility(Self.accessibility)
    }

    /// Announces the banner if it was just presented, or shown for the first time where the app asks for that: by
    /// speaking its title where the kit can read it, or else by moving VoiceOver to its words.
    private func appeared() {
        guard presentation.appeared(announcing: announcement) else { return }
        let events = BannerEvents(log: log)
        switch BannerPresentation.cue(spokenTitle: spokenTitle?.resolved(in: locale)) {
        case .speak(let words):
            events.announced(spoken: true)
            announcer.announce(words)
        case .moveFocus:
            events.announced(spoken: false)
            isReadingWords = true
        }
    }

    /// What VoiceOver hears of a banner: a group whose parts keep their own elements, so its words are read and its
    /// actions and close button stay buttons. The group has no label of its own, which VoiceOver would read before the
    /// title and so say the title twice. Its symbol is decoration, since the words say what it means.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .container)
    }

    /// What VoiceOver hears of a banner's words: its title and message as one element, which it moves to and reads
    /// whole as the banner announces itself.
    static var wordsAccessibility: ViewAccessibility {
        ViewAccessibility(element: .combined)
    }
}

/// What the log may say about a banner: its tone and which parts it has, never its words.
struct BannerSummary: Equatable {
    /// The banner's tone.
    let tone: Tone
    /// Whether it has a message under its title.
    let hasMessage: Bool
    /// Whether it has actions.
    let hasActions: Bool
    /// Whether people can close it.
    let isClosable: Bool
    /// When it announces itself to VoiceOver.
    let announces: BannerAnnouncement
}

/// What a banner writes to the log, under "ui.banner": when it shows, changes and goes, and a person closing it.
struct BannerEvents: ShowingEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.banner"

    /// Events written to `log`, under the banner's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The banner appeared.
    func appeared(_ summary: BannerSummary) {
        log.notice("""
            appeared tone=\(name: summary.tone) message=\(summary.hasMessage) actions=\(summary.hasActions) \
            closable=\(summary.isClosable) announces=\(name: summary.announces)
            """)
    }

    /// The banner's tone, parts or announcing changed while it showed.
    func changed(_ summary: BannerSummary) {
        log.notice("""
            changed tone=\(name: summary.tone) message=\(summary.hasMessage) actions=\(summary.hasActions) \
            closable=\(summary.isClosable) announces=\(name: summary.announces)
            """)
    }

    /// The banner announced itself to VoiceOver: by speaking its title (`spoken`), or by moving VoiceOver to its words.
    func announced(spoken: Bool) {
        log.debug("announced spoken=\(spoken)")
    }

    /// A person closed the banner with its close button.
    func closed() {
        log.info("closed")
    }

    /// The banner went: closed, hidden by the app, or gone with its screen.
    func disappeared() {
        log.notice("disappeared")
    }
}

/// A banner's title and message, in their own view, so they're drawn again only when they change: one element for
/// VoiceOver, which the banner moves to as it announces itself.
private struct BannerWords: View {
    let title: Text
    let message: Text?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            title
                .textLook(TextLook(.emphasis, textStyle: .subheadline))
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                message
                    .textLook(TextLook(.body, textStyle: .subheadline))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .viewAccessibility(Banner<EmptyView>.wordsAccessibility)
    }
}

/// The X that closes a banner: the kit's ``InPlaceCloseButton``, in the banner's tone, which reads on its surface.
/// The banner goes in the theme's standard motion, or fades with reduced motion.
struct BannerCloseButton: View {
    let isPresented: Binding<Bool>
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        InPlaceCloseButton(tone: tone) {
            Self.close(isPresented, motion: theme.motion, events: BannerEvents(log: log))
        }
    }

    /// What the button does: writes that a person closed the banner to `events`, and sets `isPresented` to `false`,
    /// animating the change in the standard motion of `motion`.
    static func close(_ isPresented: Binding<Bool>, motion: Theme.MotionStyle, events: BannerEvents) {
        events.closed()
        withAnimation(motion.animation(.standard)) {
            isPresented.wrappedValue = false
        }
    }
}
