import Foundation
import NamusKitUI
import SwiftUI

/// The states a conversation's photos and videos are shown full screen in: an album's photo among the others; the
/// video, in the app's player; a photo protected from leaving the app; and a photo seen once, alone.
enum ChatMediaState: PageState {
    case photos
    case video
    case protected
    case viewOnce

    static let gallery = ChatMediaState.photos
}

/// One photo or video of a conversation, as its full screen holds it: the item it came in and its place there, its
/// picture, who sent it and when, whether it's a video, and what the person may do with it beyond looking.
struct ChatMediaItem: Equatable, Identifiable {
    /// The item it came in.
    let message: String
    /// Its place among the item's pictures: 0 for a photo, a video or a photo seen once, each of an album's photos its
    /// own.
    let index: Int
    /// The picture's identity, as the viewer loads it. Another item may hold the same picture, as a photo sent again
    /// does, so the full screen knows each photo and video by its ``id``.
    let picture: String
    /// Who sent it, by name: "You" for the person.
    let sender: String
    /// When it was sent.
    let date: Date
    /// A photo, or a video with its length.
    let kind: GalleryItem.Kind
    /// What the person may do with it beyond looking.
    let access: MediaViewerItem.Access

    /// Its identity on the full screen: the item it came in and its place there, which no other photo or video of the
    /// conversation shares, though its picture may.
    var id: String {
        Self.id(of: message, at: index)
    }

    /// The identity of the picture at `index` of the item `message`, as the full screen and an album's tiles know it.
    static func id(of message: String, at index: Int) -> String {
        "\(message)#\(index)"
    }

    /// The photos and videos `message` holds, sent by `sender`: its photo, its video, each of its album's photos, or
    /// its photo seen once while it's still unopened; protected where the item is.
    static func items(in message: SampleMessage, sender: String) -> [ChatMediaItem] {
        let access: MediaViewerItem.Access = message.flags.contains(.protected) ? .protected : .open
        func item(_ index: Int, _ picture: String, _ kind: GalleryItem.Kind, _ access: MediaViewerItem.Access)
            -> ChatMediaItem {
            ChatMediaItem(
                message: message.id, index: index, picture: picture, sender: sender, date: message.date, kind: kind,
                access: access
            )
        }
        switch message.content {
        case .photo(let image): return [item(0, image, .photo, access)]
        case .video(let image, let length, _): return [item(0, image, .video(length: length), access)]
        case .album(let images): return images.enumerated().map { item($0.offset, $0.element, .photo, access) }
        case .viewOncePhoto(let image, isOpened: false): return [item(0, image, .photo, .viewOnce)]
        default: return []
        }
    }

    /// The picture, as the viewer and its pages draw it, known by the item's ``id``.
    var galleryItem: GalleryItem {
        GalleryItem(id: id, image: ImageReference(id: picture), kind: kind)
    }
}

/// A conversation's photos and videos shown full screen, as the page keeps them: every one, oldest first, or a photo
/// seen once alone; the one showing; and the video's player. Deleting removes every photo of the item the one showing
/// came in. Swiping to another pauses the video. A conversation opens it through ``ChatThread/perform(_:at:)``.
struct ChatMedia: Equatable {
    /// The photos and videos, oldest first.
    private(set) var items: [ChatMediaItem]
    /// The index of the one showing.
    private(set) var selection: Int
    /// Where the video's player is.
    private(set) var playback = PlaybackState.paused
    /// How far into the video the player is.
    var position = Duration.zero
    /// Whether the video plays without sound.
    var isMuted = false

    /// `all`, a conversation's photos and videos oldest first, opened at the picture at `index` of the item `message`:
    /// a photo seen once alone, and only before it's opened; nil where that item holds no such picture.
    init?(_ all: [ChatMediaItem], opening message: String, at index: Int) {
        guard let opened = all.first(where: { $0.message == message && $0.index == index }) else { return nil }
        items = opened.access == .viewOnce ? [opened] : all.filter { $0.access != .viewOnce }
        selection = items.firstIndex { $0.id == opened.id } ?? 0
    }

    /// The featured conversation's photos and videos in `state`, at `now`, opened as a tap in the conversation opens
    /// them: at an album's second photo, at the video paused part of the way in, at the protected stall map, or at
    /// the photo seen once.
    init(_ state: ChatMediaState, now: Date) {
        var thread = ChatThread(.oneToOne, now: now)
        let opening: ChatAction = switch state {
        case .photos: .open("m11", index: 1)
        case .video: .open("m10", index: 0)
        case .protected: .open("m3", index: 0)
        case .viewOnce: .open("m14", index: 0)
        }
        let media = thread.perform(opening, at: now)
        items = media?.items ?? []
        selection = media?.selection ?? 0
        if state == .video {
            position = .seconds(12)
        }
    }

    /// The photo or video showing; nil with none left.
    var showing: ChatMediaItem? {
        items.indices.contains(selection) ? items[selection] : nil
    }

    /// Whether every photo and video is gone, so the full screen closes.
    var isEmpty: Bool {
        items.isEmpty
    }

    /// What Delete asks before it deletes the item the one showing came in, naming what goes.
    var deleteQuestion: String {
        guard let showing else { return "" }
        let count = items.filter { $0.message == showing.message }.count
        if count > 1 {
            return "Delete all \(count) photos of this album?"
        }
        if case .video = showing.kind {
            return "Delete this video?"
        }
        return "Delete this photo?"
    }

    /// Shows the photo or video at `index`, pausing the video.
    mutating func show(_ index: Int) {
        guard index != selection else { return }
        selection = index
        playback = .paused
    }

    /// Takes out the item the one showing came in, with every photo of it, and shows the one after them, or the last
    /// one left; returns the item's identity, for the conversation to delete it, or nil with nothing showing.
    mutating func delete() -> String? {
        guard let message = showing?.message, let start = items.firstIndex(where: { $0.message == message }) else {
            return nil
        }
        items.removeAll { $0.message == message }
        selection = min(start, max(items.count - 1, 0))
        playback = .paused
        return message
    }

    /// Plays the video.
    mutating func play() {
        playback = .playing
    }

    /// Pauses the video.
    mutating func pause() {
        playback = .paused
    }
}

/// A conversation's photos and videos full screen, opened from the conversation at the one tapped: a swipe moves
/// between them, oldest first, and a photo zooms; who sent each and when is over it, and Reply, Save and Delete under
/// it. Reply goes back to the conversation to answer the item; Save, which the app does, says it's done; Delete asks
/// first, naming what goes, then deletes the item in the conversation, and closes the screen once nothing's left. A
/// protected photo and a photo seen once offer no Save; a photo seen once shows alone. The video plays in the app's
/// player, which the sample stands in for with its frame and the kit's controls.
///
/// It fills a ``MediaViewer`` with ``MediaViewerItem``s and ``MediaViewerAction``s, the video slot with a
/// ``LoadedImage`` under ``MediaControls``, and says a save is done with a ``Toast``.
struct ChatMediaPage: View {
    @State private var media: ChatMedia
    /// Whether Delete is asking first.
    @State private var asksToDelete = false
    /// The photo or video just saved, while the toast says so.
    @State private var saved: ChatMediaItem?
    private let perform: (ChatAction) -> Void

    @Environment(\.dismiss) private var dismiss

    /// The featured conversation's photos and videos in `state`, at `now`. The state sets the page up once, as it
    /// opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: ChatMediaState, now: Date = .now) {
        _media = State(initialValue: ChatMedia(state, now: now))
        perform = { _ in }
    }

    /// The photos and videos `media` holds, as a conversation opens them, asking the conversation through `perform`
    /// to answer or delete an item.
    init(media: ChatMedia, perform: @escaping (ChatAction) -> Void) {
        _media = State(initialValue: media)
        self.perform = perform
    }

    var body: some View {
        MediaViewer(
            media.items.map(viewerItem),
            selection: Binding { media.selection } set: { media.show($0) },
            actions: actions
        ) {
            dismiss()
        } video: { item in
            ChatVideoPlayer(item: item, media: $media)
        }
        .confirmationDialog(
            Text(verbatim: media.deleteQuestion),
            isPresented: $asksToDelete,
            titleVisibility: .visible
        ) {
            Button(String("Delete for Me"), role: .destructive) { delete() }
            Button(String("Cancel"), role: .cancel) {}
        }
        .toast(item: $saved) { item in
            Toast(Text(verbatim: item.kind == .photo ? "Photo saved" : "Video saved"))
        }
    }

    /// Reply, Save and Delete, which asks first; the viewer offers no Save on a protected photo or one seen once.
    private var actions: [MediaViewerAction] {
        [
            MediaViewerAction(
                Text(verbatim: "Reply"), kind: .reply, systemImage: "arrowshape.turn.up.backward"
            ) { _ in
                reply()
            },
            MediaViewerAction(Text(verbatim: "Save"), kind: .save, systemImage: "square.and.arrow.down") { _ in
                saved = media.showing
            },
            MediaViewerAction(Text(verbatim: "Delete"), kind: .delete, systemImage: "trash", role: .destructive) { _ in
                asksToDelete = true
            }
        ]
    }

    /// `item` as the viewer shows it: its picture, who sent it, "You" for the person, and when.
    private func viewerItem(_ item: ChatMediaItem) -> MediaViewerItem {
        MediaViewerItem(item.galleryItem, author: Text(verbatim: item.sender), date: item.date, access: item.access)
    }

    /// Goes back to the conversation to answer the item the one showing came in.
    private func reply() {
        guard let message = media.showing?.message else { return }
        perform(.reply(message))
        dismiss()
    }

    /// Deletes the item the one showing came in, in the conversation too, and closes once nothing's left.
    private func delete() {
        guard let message = media.delete() else { return }
        perform(.delete(message))
        if media.isEmpty {
            dismiss()
        }
    }
}

/// The app's player in the viewer's video slot, as the sample stands in for it: the video's frame, with the kit's
/// controls over its foot, playing and pausing the page's player.
private struct ChatVideoPlayer: View {
    let item: MediaViewerItem
    @Binding var media: ChatMedia

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let length: Duration = if case .video(let length) = item.media.kind { length ?? .zero } else { .zero }
        LoadedImage(item.media.image, contentMode: .fit)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .overlay(alignment: .bottom) {
                MediaControls(
                    state: media.playback,
                    position: $media.position,
                    duration: length,
                    isMuted: $media.isMuted
                ) {
                    media.play()
                } onPause: {
                    media.pause()
                }
                .padding(theme.spacing.medium)
            }
    }
}

#Preview("Chat media") {
    PagePreview(.chatMedia) { (state: ChatMediaState) in
        ChatMediaPage(state: state)
    }
}
