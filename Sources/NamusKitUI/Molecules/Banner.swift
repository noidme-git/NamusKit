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
/// watch the binding to act when people close it. The close button is the kit's borderless ``IconButton`` at the
/// small control size, about 30 points across at the regular density and text size, so it looks, grows and answers
/// taps as the kit's other icon buttons do: it's named "Close" in the kit's own strings and takes taps over at least
/// ``HitArea/minimumSize``. That's the banner's one close button, not a smaller glyph in the secondary text colour.
///
/// The symbol and the close button are in the tone's text colour and the words in the theme's text colour, all of
/// which read on the tone's surface. VoiceOver reads the banner's words, then its actions and the close button.
///
/// The banner writes to the log under "ui.banner": at notice when it appears, when its tone or parts change and when
/// it goes, and at info when people close it. It writes its tone and which parts it has, never its words or symbol.
///
/// Don't use it for a message people must answer before going on: that's an alert.
///
/// - Made of: an ``Icon`` in the tone, the title and message, the actions, and an ``IconButton`` to close it, on the
///   theme's card surface in the tone.
/// - Used by: an app's screens, above their content.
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
        self.title = title
        self.message = message
        self.systemImage = systemImage
        self.tone = tone
        self.isPresented = isPresented
        self.actions = actions()
    }

    @Environment(\.resolvedTheme) private var theme

    /// What the log may say about the banner: its tone and which parts it has.
    var summary: BannerSummary {
        BannerSummary(
            tone: tone,
            hasMessage: message != nil,
            hasActions: Actions.self != EmptyView.self,
            isClosable: isPresented != nil
        )
    }

    /// The banner, or nothing while it isn't presented.
    public var body: some View {
        if isPresented?.wrappedValue ?? true {
            let colors = theme.palette[tone]
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.small) {
                if let systemImage {
                    Icon(systemImage: systemImage, coloring: .tone(tone))
                }
                VStack(alignment: .leading, spacing: theme.spacing.small) {
                    BannerWords(title: title, message: message)
                    actions
                        .buttonStyle(.borderless)
                        .font(theme.typography.font(.subheadline).weight(.semibold))
                        .tint(colors.text)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                if let isPresented {
                    BannerCloseButton(isPresented: isPresented, tone: tone)
                }
            }
            .padding(theme.spacing.medium)
            .surface(
                SurfaceRequest(role: .card, tint: tone),
                in: SurfaceShape.roundedRectangle(radius: theme.corners.medium)
            )
            .viewAccessibility(Self.accessibility)
            .logsShowing(summary, as: BannerEvents.self)
        }
    }

    /// What VoiceOver hears of a banner: a group whose parts keep their own elements, so its title and message are
    /// read in turn and its actions and close button stay buttons. The group has no label of its own, which VoiceOver
    /// would read before the title and so say the title twice. Its symbol is decoration, since the words say what it
    /// means.
    static var accessibility: ViewAccessibility {
        ViewAccessibility(element: .container)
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
            closable=\(summary.isClosable)
            """)
    }

    /// The banner's tone or parts changed while it showed.
    func changed(_ summary: BannerSummary) {
        log.notice("""
            changed tone=\(name: summary.tone) message=\(summary.hasMessage) actions=\(summary.hasActions) \
            closable=\(summary.isClosable)
            """)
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

/// A banner's title and message, in their own view, so they're drawn again only when they change.
private struct BannerWords: View {
    let title: Text
    let message: Text?

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            title
                .textLook(TextLook(.subheadline, weight: .semibold))
                .fixedSize(horizontal: false, vertical: true)
            if let message {
                message
                    .textLook(TextLook(.subheadline))
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
    }
}

/// The X that closes a banner: the kit's borderless ``IconButton``, small, in the banner's tone, which reads on its
/// surface. The banner goes in the theme's standard motion, or fades with reduced motion.
struct BannerCloseButton: View {
    let isPresented: Binding<Bool>
    let tone: Tone

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    var body: some View {
        IconButton(
            Text("Close", bundle: #bundle, comment: "The spoken name of the X button that closes a banner."),
            systemImage: "xmark",
            style: .borderless(tone),
            role: .close
        ) {
            Self.close(isPresented, motion: theme.motion, events: BannerEvents(log: log))
        }
        .controlSize(.small)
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
