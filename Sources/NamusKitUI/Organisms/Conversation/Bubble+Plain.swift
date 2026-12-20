import SwiftUI

extension Bubble where Footer == EmptyView {
    /// Creates a bubble.
    ///
    /// - Parameters:
    ///   - side: The author's side: trailing for the person using the app, leading for everyone else.
    ///   - run: Where the item sits in its run of items from one author; alone by default.
    ///   - date: When the item was sent.
    ///   - status: How far it got, for what the person sent; nil, the default, for anyone else's.
    ///   - flags: The marks it carries beside its time; none by default.
    ///   - style: How the bubble holds its content: on its surface, the default; a photo or a video alone; or a few
    ///     emoji alone.
    ///   - sender: Who wrote it, shown over the first bubble of someone else's run; nil, the default, outside groups.
    ///   - forwarding: How often it was forwarded; nil, the default, for an item written here.
    ///   - quote: The item it answers; nil, the default, for none.
    ///   - reactions: The reactions to it, shown under it; none by default.
    ///   - onQuoteTap: What a tap on the quote does, such as scrolling to the quoted item; nil, the default, for none.
    ///   - onReactionTap: What a tap on a reaction does, such as adding or taking back the person's own.
    ///   - onRetry: What Try Again does where sending failed; nil, the default, for no Try Again.
    ///   - onReply: What a reply does, asked for by a swipe or by name, such as quoting the item in the composer; nil,
    ///     the default, for no reply.
    ///   - content: The item's content.
    public init(
        side: HorizontalEdge,
        run: RunPosition = .alone,
        date: Date,
        status: DeliveryStatus? = nil,
        flags: TimestampLine.Flags = [],
        style: BubbleStyle = .standard,
        sender: BubbleSender? = nil,
        forwarding: BubbleForwarding? = nil,
        quote: QuoteSummary? = nil,
        reactions: [ReactionSummary] = [],
        onQuoteTap: (() -> Void)? = nil,
        onReactionTap: @escaping (ReactionSummary.ID) -> Void = { _ in },
        onRetry: (() -> Void)? = nil,
        onReply: (() -> Void)? = nil,
        @ViewBuilder content: () -> Content
    ) {
        self.init(
            side: side,
            run: run,
            date: date,
            status: status,
            flags: flags,
            style: style,
            sender: sender,
            forwarding: forwarding,
            quote: quote,
            reactions: reactions,
            onQuoteTap: onQuoteTap,
            onReactionTap: onReactionTap,
            onRetry: onRetry,
            onReply: onReply,
            content: content,
            footer: { EmptyView() }
        )
    }
}
