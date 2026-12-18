import NamusKitCore
import SwiftUI

/// One entry in a list of what happened, such as "Meera replied to your comment" or "Your booking for Saturday is
/// confirmed": who or what it's about at the leading edge, the app's sentence, when it happened, a thumbnail of what
/// it's about where there's one, and a mark while it's unread.
///
/// The app writes the sentence, with the names and counts in it, such as "Meera, Kiran and 4 more liked your photo",
/// and passes who or what it's about as the leading content: an ``Avatar``, an ``AvatarStack`` for several people, or
/// an ``IconTile`` for news of the app's own. The thumbnail loads through the app's image loader, as a ``LoadedImage``
/// does. A tap opens what the entry is about; where the app lets it be deleted, a swipe in a list deletes it, as
/// VoiceOver's Delete action does anywhere.
///
/// ```swift
/// NotificationRow(Text(entry.sentence), id: entry.id, date: entry.date, isUnread: !entry.isRead,
///                 thumbnail: entry.photo) {
///     Avatar(entry.actorName, image: actorPhoto)
/// } onOpen: {
///     open(entry)
/// } onDelete: {
///     delete(entry)
/// }
/// ```
///
/// - States: unread, with the theme's accent dot at the trailing edge; read; with a thumbnail, beside the sentence or,
///   at accessibility text sizes, under it; the app's sentence grouping several people.
/// - Interactions: a tap runs `onOpen`; a swipe in a list, or VoiceOver's Delete action, runs `onDelete`, where given;
///   VoiceOver's Try Again loads a thumbnail that failed to load again.
///
/// VoiceOver reads the row as one button: "Unread" first while it is, then the sentence and when it happened in full,
/// with Delete among its actions where it can be deleted, and Try Again where its thumbnail failed to load, so the
/// thumbnail never takes a tap of its own: a tap on it opens the entry. The leading content is skipped, since the
/// sentence names who or what it's about. The row shows the theme's focus ring under a keyboard, takes taps across its
/// whole width, at least the theme's row height tall, and every part starts at the leading edge, so it mirrors in
/// right-to-left languages. Its spacing and thumbnail come from ``NotificationRowTokens``.
///
/// It writes to the log under "ui.notification-row", at info, a person opening or deleting the entry, with its
/// identifier redacted: never its words, who it's about, or when. Its thumbnail writes its own loads, and a person
/// asking to try again.
///
/// Don't use it for a conversation: that's a row of the app's inbox. Don't use it for a call: that's a ``CallRow``.
///
/// - Made of: the app's leading content, the sentence in the body text role with a ``TextMarkRoom``, a
///   ``TimestampText``, a ``LoadedImage`` thumbnail and an ``IndicatorDot``, as one button.
/// - Used by: an app's notifications, activity and updates lists.
public struct NotificationRow<Leading: View>: View {
    private let text: Text
    private let id: String
    private let date: Date
    private let isUnread: Bool
    private let thumbnail: ImageReference?
    private let leading: Leading
    private let onOpen: () -> Void
    private let onDelete: (() -> Void)?

    /// Creates an entry in a list of what happened.
    ///
    /// - Parameters:
    ///   - text: What happened, as the app writes it, such as "Meera replied to your comment".
    ///   - id: The entry's identifier, which the kit's logs write only redacted.
    ///   - date: When it happened.
    ///   - isUnread: Whether the person hasn't opened it yet.
    ///   - thumbnail: A picture of what it's about, such as the photo liked; nil, the default, for none.
    ///   - leading: Who or what it's about, such as an ``Avatar`` or an ``IconTile``.
    ///   - onOpen: What a tap does: open what it's about.
    ///   - onDelete: What deleting it does; nil, the default, where it can't be deleted.
    public init(
        _ text: Text,
        id: String,
        date: Date,
        isUnread: Bool,
        thumbnail: ImageReference? = nil,
        @ViewBuilder leading: () -> Leading,
        onOpen: @escaping () -> Void,
        onDelete: (() -> Void)? = nil
    ) {
        self.text = text
        self.id = id
        self.date = date
        self.isUnread = isUnread
        self.thumbnail = thumbnail
        self.leading = leading()
        self.onOpen = onOpen
        self.onDelete = onDelete
    }

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.imageLoader) private var loader
    @EnvironmentLog private var log
    /// Where the thumbnail's load is, as the thumbnail reports it.
    @State private var thumbnailStage = LoadedImageStage.loading
    /// The times VoiceOver's "Try Again" asked to load the thumbnail again.
    @State private var retries = 0

    /// The row.
    public var body: some View {
        let metrics = NotificationRowMetrics(theme.components.notificationRow, in: theme)
        let events = NotificationRowEvents(log: log)
        let accessibility = NotificationRowLook.accessibility(
            canDelete: onDelete != nil,
            thumbnail: thumbnail.map { LoadedImageReading(thumbnailStage, of: $0, hasLoader: loader != nil) }
        )
        Button {
            NotificationRowLook.open(id, events: events, onOpen: onOpen)
        } label: {
            content(metrics: metrics)
        }
        .buttonStyle(MarkButtonStyle(focusShape: theme.corners.control))
        .viewAccessibility(accessibility) { (action: NotificationRowLook.Action) in
            switch action {
            case .delete: delete(events: events)
            case .retry: LoadedImageLook.retry(attempt: $retries, events: LoadedImageEvents(log: log))
            }
        }
        .swipeActions(edge: .trailing, allowsFullSwipe: true) {
            if onDelete != nil {
                Button(role: .destructive) {
                    delete(events: events)
                } label: {
                    Label {
                        Text(KitWords.delete)
                    } icon: {
                        Image(systemName: "trash")
                    }
                }
            }
        }
    }

    /// Deletes the entry, where the app lets it be deleted.
    private func delete(events: NotificationRowEvents) {
        if let onDelete {
            NotificationRowLook.delete(id, events: events, onDelete: onDelete)
        }
    }

    /// The leading content, the sentence and its time, the thumbnail beside or under them, and the unread mark.
    private func content(metrics: NotificationRowMetrics) -> some View {
        let stacksThumbnail = NotificationRowLook.stacksThumbnail(in: theme)
        return HStack(alignment: .top, spacing: metrics.spacing) {
            leading
                .viewAccessibility(NotificationRowLook.leadingAccessibility)
            VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
                text
                    .textRole(.body)
                    .fixedSize(horizontal: false, vertical: true)
                    .textMarkRoom(.top)
                TimestampText(date)
                if stacksThumbnail, let thumbnail {
                    thumbnailView(thumbnail, side: metrics.thumbnailSide)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if !stacksThumbnail, let thumbnail {
                thumbnailView(thumbnail, side: metrics.thumbnailSide)
            }
            if isUnread {
                IndicatorDot()
                    .viewAccessibility(NotificationRowLook.unreadAccessibility)
            }
        }
        .padding(.vertical, theme.spacing.xSmall)
        .frame(minHeight: theme.density.minimumRowHeight)
        .contentShape(.rect)
    }

    /// The square thumbnail of what the entry is about: inside the row's button, a failed load shows its placeholder,
    /// and the row offers to try again. The row hears this picture's load alone, not one of the app's in the leading
    /// content.
    private func thumbnailView(_ reference: ImageReference, side: CGFloat) -> some View {
        LoadedImage(reference, failure: .placeholder, retries: retries)
            .frame(width: side, height: side)
            .hearsLoadedImage($thumbnailStage)
    }
}

#Preview("Notification row") {
    let now = Date.now
    ThemesPreview {
        VStack(spacing: 0) {
            NotificationRow(
                Text(verbatim: "Meera replied to your comment"),
                id: "1",
                date: now.addingTimeInterval(-600),
                isUnread: true,
                thumbnail: ImageReference(id: "photo")
            ) {
                Avatar("Meera")
            } onOpen: {
            } onDelete: {
            }
            NotificationRow(
                Text(verbatim: "Your booking for Saturday is confirmed"),
                id: "2",
                date: now.addingTimeInterval(-86_400),
                isUnread: false
            ) {
                IconTile(Icon(systemImage: "calendar"), fill: .accent)
            } onOpen: {
            }
        }
        .frame(width: 360)
    }
}
