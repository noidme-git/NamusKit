import NamusKitCore
import SwiftUI

/// The screen where people look over the photos and videos they picked before sending them: the media full screen, the
/// app's tools over it, and a caption and Send under it.
///
/// The app passes how many items there are and their preview, such as a pager of the items; the template draws the
/// preview edge to edge, under the bars and the safe areas, the app's tools and options over its top, each group on
/// the theme's surface for controls over media, and at the bottom, on the theme's bar surface, the thumbnails, the
/// caption with a ``SendButton`` beside it, and who it goes to. The bottom bar rises with the keyboard as people type
/// the caption, and the preview stays where it is. Send waits while there's nothing to send, as after people remove
/// the last item. Each part is a slot the app fills or leaves out:
///
/// - `preview`: the items, full screen, such as a pager of photos and videos.
/// - `tools`: the app's editor, such as crop, draw and text, at the top's leading edge. The editing canvases stay in
///   the app.
/// - `options`: how it's sent, such as view once or full quality, at the top's trailing edge, given a
///   ``MediaSendProxy`` whose ``MediaSendProxy/option(_:isOn:)`` writes each change. A protected send, where the app
///   doesn't let people change how it's shared, hides them.
/// - `thumbnails`: a strip of the items, given the proxy to remove one, over the caption.
/// - `caption`: the app's caption field, without an attach button, given the proxy to send on Return.
/// - `recipients`: who it goes to, under the caption.
///
/// ```swift
/// MediaSendTemplate(itemCount: picked.count, isProtected: chat.isProtected) {
///     MediaPager(picked, selection: $current)
/// } tools: {
///     EditorTools(item: picked[current])
/// } options: { send in
///     Toggle("View Once", isOn: send.option(0, isOn: $viewOnce))
/// } thumbnails: { send in
///     ThumbnailStrip(picked) { index in send.remove(at: index) }
/// } caption: { send in
///     TextField("Add a caption", text: $caption).onSubmit { send.send() }
/// } recipients: {
///     Text(chat.name)
/// } remove: { index in
///     picked.remove(at: index)
/// } send: {
///     chat.send(picked, caption: caption, viewOnce: viewOnce)
/// }
/// ```
///
/// VoiceOver reads the template as a container: the tools and options, as a group, then the preview, then the bottom
/// bar, as a group: the thumbnails, the caption, Send and who it goes to. The template writes to the log under
/// "ui.media-send-template": at notice when it appears and goes; at info each option people change, by its position
/// among the options from 0 and its new state, each item removed, by its position, and each send, with how many items
/// go. Never the media, the caption, who it goes to or the app's words. The send button writes its own taps, as a
/// ``SendButton`` does under "ui.send-button".
///
/// Don't use it to show media people received, which is a viewer, or to pick the media, which is the system's picker.
///
/// - Made of: the template frame, the templates' full-bleed stage, the theme's surfaces for controls over media and
///   for bars, and a ``SendButton``.
/// - Used by: an app's send screen for photos and videos, and its story and status composers.
public struct MediaSendTemplate<
    Preview: View, Tools: View, Options: View, Thumbnails: View, Caption: View, Recipients: View
>: View {
    private let itemCount: Int
    private let isProtected: Bool
    private let preview: Preview
    private let tools: Tools
    private let options: (MediaSendProxy) -> Options
    private let thumbnails: (MediaSendProxy) -> Thumbnails
    private let caption: (MediaSendProxy) -> Caption
    private let recipients: Recipients
    private let remove: @MainActor (Int) -> Void
    private let send: @MainActor () -> Void

    /// Creates a media-send screen.
    ///
    /// - Parameters:
    ///   - itemCount: How many items go, which a send writes; with none, Send waits.
    ///   - isProtected: Whether the app doesn't let people change how it's shared: it hides the options. False by
    ///     default.
    ///   - preview: The items, full screen.
    ///   - tools: The app's editor tools, at the top's leading edge; none by default.
    ///   - options: How it's sent, at the top's trailing edge, built with the proxy; none by default.
    ///   - thumbnails: A strip of the items, built with the proxy; none by default.
    ///   - caption: The app's caption field, built with the proxy; none by default.
    ///   - recipients: Who it goes to, under the caption; none by default.
    ///   - remove: The app's removal of the item at an index, as the proxy asks; nothing by default.
    ///   - send: The app's send, from the send button or the proxy.
    public init(
        itemCount: Int,
        isProtected: Bool = false,
        @ViewBuilder preview: () -> Preview,
        @ViewBuilder tools: () -> Tools = { EmptyView() },
        @ViewBuilder options: @escaping (MediaSendProxy) -> Options = { _ in EmptyView() },
        @ViewBuilder thumbnails: @escaping (MediaSendProxy) -> Thumbnails = { _ in EmptyView() },
        @ViewBuilder caption: @escaping (MediaSendProxy) -> Caption = { _ in EmptyView() },
        @ViewBuilder recipients: () -> Recipients = { EmptyView() },
        remove: @escaping @MainActor (Int) -> Void = { _ in },
        send: @escaping @MainActor () -> Void
    ) {
        self.itemCount = itemCount
        self.isProtected = isProtected
        self.preview = preview()
        self.tools = tools()
        self.options = options
        self.thumbnails = thumbnails
        self.caption = caption
        self.recipients = recipients()
        self.remove = remove
        self.send = send
    }

    @Environment(\.resolvedTheme) private var theme
    @EnvironmentLog private var log

    /// The media-send screen.
    public var body: some View {
        let proxy = MediaSendProxy(
            itemCount: itemCount,
            events: MediaSendTemplateEvents(log: log),
            remove: remove,
            send: send
        )
        TemplateScreen(MediaSendTemplateEvents.self) { arrangement in
            TemplateStage {
                preview
            } content: {
                Color.clear
            } top: {
                HStack(alignment: .top, spacing: theme.spacing.medium) {
                    if Tools.self != EmptyView.self {
                        tools
                            .padding(theme.spacing.xSmall)
                            .surface(.overlayOnMedia)
                    }
                    Spacer(minLength: 0)
                    if !isProtected, Options.self != EmptyView.self {
                        options(proxy)
                            .padding(theme.spacing.xSmall)
                            .surface(.overlayOnMedia)
                    }
                }
                .padding(.horizontal, arrangement.margin)
                .padding(.vertical, theme.spacing.small)
            } bottom: {
                VStack(spacing: theme.spacing.small) {
                    thumbnails(proxy)
                    HStack(alignment: .bottom, spacing: theme.spacing.small) {
                        caption(proxy)
                            .frame(maxWidth: .infinity, alignment: .leading)
                        SendButton(mode: .send) {
                            proxy.send()
                        }
                        .disabled(!MediaSendTemplateLook.canSend(itemCount: itemCount))
                    }
                    recipients
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                .padding(.horizontal, arrangement.margin)
                .padding(.vertical, theme.spacing.small)
                .surface(.bar, extendingInto: .bottom)
            }
        }
    }
}

/// What a media-send screen's options, thumbnails and caption act with: how many items go, sending, removing an item,
/// and options that write each change.
///
/// The template gives the slots one as it draws them.
@MainActor
public struct MediaSendProxy {
    private let events: MediaSendTemplateEvents
    private let removeItem: @MainActor (Int) -> Void
    private let sendItems: @MainActor () -> Void

    /// How many items go.
    public let itemCount: Int

    /// A proxy for `itemCount` items, writing to `events`, removing with `remove` and sending with `send`.
    init(
        itemCount: Int,
        events: MediaSendTemplateEvents,
        remove: @escaping @MainActor (Int) -> Void,
        send: @escaping @MainActor () -> Void
    ) {
        self.itemCount = itemCount
        self.events = events
        removeItem = remove
        sendItems = send
    }

    /// Sends the items, as the send button does, such as from the caption's Return, and writes how many go; with no
    /// items, as after people removed the last, does nothing.
    public func send() {
        guard MediaSendTemplateLook.canSend(itemCount: itemCount) else { return }
        events.sendTapped(count: itemCount)
        sendItems()
    }

    /// Removes the item at `index`, from 0, through the app's remove, and writes which.
    public func remove(at index: Int) {
        events.itemRemoved(index: index)
        removeItem(index)
    }

    /// `isOn`, an option of how it's sent, such as view once, at `index` among the options from 0: each change people
    /// make through it is written, with the option's position and its new state, then passed to the app.
    public func option(_ index: Int, isOn: Binding<Bool>) -> Binding<Bool> {
        let events = events
        return Binding(
            get: { isOn.wrappedValue },
            set: { newValue in
                guard newValue != isOn.wrappedValue else { return }
                events.optionToggled(index: index, isOn: newValue)
                isOn.wrappedValue = newValue
            }
        )
    }
}

/// A media-send screen's rule: whether there's anything to send. Pure value code.
enum MediaSendTemplateLook {
    /// Whether `itemCount` items can be sent: at least one. With none, as after people remove the last, Send waits and
    /// the proxy's send does nothing.
    static func canSend(itemCount: Int) -> Bool {
        itemCount > 0
    }
}

/// What a media-send screen writes to the log, under "ui.media-send-template", besides what every template writes:
/// each option changed, item removed and send. Positions and counts only, never the media or the app's words.
struct MediaSendTemplateEvents: TemplateEvents {
    /// The category a media-send screen writes under.
    static let category = "ui.media-send-template"

    let log: Log

    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// People turned the option at `index`, from 0, on or off.
    func optionToggled(index: Int, isOn: Bool) {
        log.info("optionToggled index=\(index) isOn=\(isOn)")
    }

    /// People removed the item at `index`, from 0.
    func itemRemoved(index: Int) {
        log.info("itemRemoved index=\(index)")
    }

    /// People sent `count` items.
    func sendTapped(count: Int) {
        log.info("sendTapped count=\(count)")
    }
}
