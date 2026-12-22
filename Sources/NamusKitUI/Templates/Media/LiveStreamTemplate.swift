import NamusKitCore
import SwiftUI

/// A stream screen: the app's player full screen, its header at the top, and what the host pins, such as a product,
/// over its chat at the bottom, on the theme's scrim over the stream; before it starts, what's coming in the chat's
/// place.
///
/// The player, the stream and the chat's messages stay the app's; the template draws the frame around them, by the
/// stream's ``StreamPhase``:
///
/// - `stream`: the app's player, edge to edge, under the bars and the safe areas; before it starts, such as its
///   cover; once it's ended, its playback.
/// - `header`: the app's, at the top: such as the host's ``Avatar`` and name, the app's mark that it's on now, and
///   how many watch in a ``CountText``. The template adds no word of its own to it.
/// - `pinned`: while it's live and once it's ended, what the host pins, such as the product they show in a compact
///   ``ProductCard`` with its add, built with the proxy, which writes what's pinned opened.
/// - `chat`: while it's live and once it's ended, the app's timeline and ``Composer``, or the timeline alone for
///   people who can't write in it. With what's pinned it takes at most the theme's share of the screen for a
///   panel, ``Theme/Layout/panelShare``, and the larger ``Theme/Layout/stackedPanelShare`` at accessibility text
///   sizes, so the stream shows above it.
/// - `upcoming`: before it starts, in the chat's place, such as a list of what's coming with a reminder for each,
///   built with the proxy, which writes a reminder turned on or off.
///
/// ```swift
/// LiveStreamTemplate(phase: stream.phase) {
///     StreamPlayer(stream)
/// } header: {
///     HStack { Avatar(host.photo); Text(host.name); OnNowMark(); CountText(stream.watching) }
/// } pinned: { proxy in
///     ProductCard(pinned, onAdd: { cart.add(pinned) }) { proxy.openPinned { open(pinned) } }
///         .productCardStyle(.compact)
/// } chat: {
///     StreamChat(messages, canWrite: stream.canWrite)
/// } upcoming: { proxy in
///     ForEach(schedule) { show in
///         Toggle("Remind me", isOn: proxy.reminder(isOn: $reminders[show.id, default: false]))
///     }
/// }
/// ```
///
/// - States: upcoming, live and ended.
/// - Interactions: the app's header, player, pinned part, chat and reminders.
///
/// VoiceOver reads the header first, then the player as the app made it, then what's pinned, which the app's card
/// names, and the chat as a group of its own, apart from what's pinned, which people move into to read: the template
/// never announces a message as it comes. The bars take the screen's width, so their words wrap at accessibility text
/// sizes, and every part mirrors in right-to-left languages but the stream. The template writes to the log under
/// "ui.live-stream-template": at notice as it appears and goes, and the stream's phase as it shows and changes,
/// `upcoming`, `live` or `ended`; at info what's pinned opened and a reminder turned on or off, through the proxy.
/// Never the stream, the host, a message or what's pinned.
///
/// Don't use it for a call, which is a ``CallTemplate``, or for a video people only watch, which is the app's player.
///
/// - Made of: the template screen and its stage, the app's stream edge to edge, its header and its chat on the
///   theme's scrim over media.
/// - Used by: an app's live shopping and broadcast screens.
public struct LiveStreamTemplate<Stream: View, Header: View, Pinned: View, Chat: View, Upcoming: View>: View {
    private let phase: StreamPhase
    private let stream: Stream
    private let header: Header
    private let pinned: (LiveStreamProxy) -> Pinned
    private let chat: Chat
    private let upcoming: (LiveStreamProxy) -> Upcoming

    /// Creates a stream screen.
    ///
    /// - Parameters:
    ///   - phase: Where the stream stands.
    ///   - stream: The app's player.
    ///   - header: The app's header: the host, that it's on now, how many watch.
    ///   - pinned: What the host pins, such as the product they show, built with the proxy; none by default.
    ///   - chat: The app's timeline and composer; none by default.
    ///   - upcoming: What's coming, before it starts, built with the proxy; none by default.
    public init(
        phase: StreamPhase,
        @ViewBuilder stream: () -> Stream,
        @ViewBuilder header: () -> Header,
        @ViewBuilder pinned: @escaping (LiveStreamProxy) -> Pinned = { _ in EmptyView() },
        @ViewBuilder chat: () -> Chat = { EmptyView() },
        @ViewBuilder upcoming: @escaping (LiveStreamProxy) -> Upcoming = { _ in EmptyView() }
    ) {
        self.phase = phase
        self.stream = stream()
        self.header = header()
        self.pinned = pinned
        self.chat = chat()
        self.upcoming = upcoming
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The stream screen.
    public var body: some View {
        let proxy = LiveStreamProxy(events: LiveStreamTemplateEvents(log: log))
        TemplateScreen(LiveStreamTemplateEvents.self) { arrangement in
            GeometryReader { screen in
                TemplateStage(readsFirst: .top) {
                    stream
                } content: {
                    Color.clear
                } top: {
                    header
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(.horizontal, arrangement.margin)
                        .padding(.vertical, theme.spacing.small)
                } bottom: {
                    VStack(alignment: .leading, spacing: theme.spacing.small) {
                        if LiveStreamTemplateLook.showsChat(phase) {
                            pinned(proxy)
                            chat
                                .viewAccessibility(LiveStreamTemplateLook.chatAccessibility)
                        } else {
                            upcoming(proxy)
                        }
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(.horizontal, arrangement.margin)
                    .padding(.vertical, theme.spacing.small)
                    .frame(
                        maxHeight: screen.size.height * theme.layout.panelShare(stacksContent: theme.stacksContent),
                        alignment: .bottom
                    )
                }
            }
        }
        .onChange(of: phase, initial: true) { _, phase in
            LiveStreamTemplateEvents(log: log).streamShown(phase)
        }
    }
}

/// What a stream screen's pinned part and upcoming list act with: what's pinned opened and a reminder turned on or
/// off, each written as it goes to the app.
///
/// The template gives the slots one as it draws them.
@MainActor
public struct LiveStreamProxy {
    private let events: LiveStreamTemplateEvents

    /// A proxy writing to `events`.
    init(events: LiveStreamTemplateEvents) {
        self.events = events
    }

    /// Opens what's pinned through the app's `open`, such as its product screen, and writes that it was opened.
    public func openPinned(_ open: () -> Void) {
        events.pinnedOpened()
        open()
    }

    /// `isOn`, a reminder of something coming: each change people make through it is written, with its new state, then
    /// passed to the app.
    public func reminder(isOn: Binding<Bool>) -> Binding<Bool> {
        let events = events
        return Binding {
            isOn.wrappedValue
        } set: { @MainActor newValue in
            guard newValue != isOn.wrappedValue else { return }
            events.reminderToggled(isOn: newValue)
            isOn.wrappedValue = newValue
        }
    }
}

/// A stream screen's rules: what shows in each phase, and what VoiceOver makes of the chat. Pure value code.
enum LiveStreamTemplateLook {
    /// The chat: a group of its own, apart from what's pinned, which VoiceOver moves into to read the messages.
    static let chatAccessibility = ViewAccessibility(element: .container)

    /// Whether the chat and what's pinned show in `phase`: while it's live and once it's ended; before it starts,
    /// what's coming shows in their place.
    static func showsChat(_ phase: StreamPhase) -> Bool {
        phase != .upcoming
    }
}

/// What a stream screen writes to the log, under "ui.live-stream-template": the entries every template writes, the
/// stream's phase, what's pinned opened and a reminder turned on or off. Never the stream, a message or what's pinned.
struct LiveStreamTemplateEvents: TemplateEvents {
    /// The category its entries carry.
    static let category = "ui.live-stream-template"

    let log: Log

    /// Events written to `log`, under the stream template's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The screen shows the stream in `phase`, as it appears and as its phase changes.
    func streamShown(_ phase: StreamPhase) {
        log.notice("streamShown phase=\(name: phase)")
    }

    /// People opened what's pinned.
    func pinnedOpened() {
        log.info("pinnedOpened")
    }

    /// People turned a reminder on or off.
    func reminderToggled(isOn: Bool) {
        log.info("reminderToggled isOn=\(isOn)")
    }
}

#Preview("Live stream template") {
    ThemesPreview {
        LiveStreamTemplate(phase: .live) {
            Color.gray
        } header: {
            Text(verbatim: "Host")
        } chat: {
            Text(verbatim: "Hello")
        }
        .frame(width: 390, height: 600)
    }
}
