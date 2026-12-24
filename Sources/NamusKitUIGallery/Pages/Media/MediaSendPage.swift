import Foundation
import NamusKitUI
import SwiftUI

/// The states the screen for sending picked photos and videos is shown in: one photo; an album of photos with a video
/// among them, captioned; one photo to be seen once; and photos to a conversation that keeps its media in the app.
enum MediaSendState: PageState {
    case onePhoto
    case album
    case viewOnce
    case protected

    static let gallery = MediaSendState.album
}

/// How picked photos and videos can be sent, as the send screen offers it.
enum MediaSendOption: Hashable {
    /// Seen once, then gone: for one photo alone.
    case viewOnce
    /// In full quality.
    case highQuality
}

/// Photos and videos the person picked to send, as the send screen keeps them: the items, the one showing, the
/// caption, how they go, and who they go to. One photo goes as a photo, or to be seen once; more go as an album of
/// the photos, each video on its own after it; the caption goes after them in its own words. Any item can be taken
/// out while another stays. A conversation that keeps its media in the app takes them as they are, with no options.
struct MediaSend: Equatable {
    /// The items, in the order picked.
    private(set) var items: [GalleryItem]
    /// The index of the one showing.
    var current = 0
    /// The words to send with them.
    var caption = ""
    /// Whether the one photo goes to be seen once.
    var isViewOnce = false
    /// Whether they go in full quality: the app's upload honours it, as the sample's items, which carry no quality,
    /// can't.
    var isHD = false
    /// Whether the conversation keeps its media in the app, so how they go can't change.
    let isProtected: Bool
    /// Who they go to.
    let recipient: SampleChatSubject

    /// `picked`, to go to `recipient`, in a conversation that keeps its media in the app where `isProtected`.
    init(picked: [GalleryItem], to recipient: SampleChatSubject, isProtected: Bool = false) {
        items = picked
        self.recipient = recipient
        self.isProtected = isProtected
    }

    /// The sample's picks in `state`: to the featured person, the album captioned, or to the walking group for a
    /// protected send.
    init(_ state: MediaSendState) {
        let person = SampleChatSubject.person(SampleChats.featured)
        switch state {
        case .onePhoto:
            self.init(picked: Self.picked(1), to: person)
        case .album:
            self.init(picked: Self.picked(4), to: person)
            caption = "At the fair"
        case .viewOnce:
            self.init(picked: Self.picked(1), to: person)
            isViewOnce = true
        case .protected:
            self.init(picked: Self.picked(2), to: .group(SampleChats.group("g201")), isProtected: true)
        }
    }

    /// What the person picked, as the system's picker hands it over: `count` of the sample's pictures after the
    /// `earlier` ones a conversation already took, so each pick's are new; the third of each pick a video.
    static func picked(_ count: Int, after earlier: Int = 0) -> [GalleryItem] {
        (0..<count).map { offset in
            let id = "pick-\(earlier + offset + 1)"
            return GalleryItem(
                id: id, image: ImageReference(id: id), kind: offset == 2 ? .video(length: .seconds(18)) : .photo
            )
        }
    }

    /// Whether view once is offered: for one photo alone, where how it goes may change.
    var canViewOnce: Bool {
        !isProtected && items.count == 1 && items.first?.kind == .photo
    }

    /// Whether an item can be taken out: while another stays, so there's always something to send. Cancel leaves
    /// without sending any.
    var canRemove: Bool {
        items.count > 1
    }

    /// The options offered, in the order the screen shows them: none for a protected send.
    var options: [MediaSendOption] {
        guard !isProtected else { return [] }
        return canViewOnce ? [.viewOnce, .highQuality] : [.highQuality]
    }

    /// What goes into the conversation, in order: the one photo, to be seen once where it goes so, or an album of the
    /// photos; each video; then the caption, trimmed; nothing with nothing picked.
    var contents: [SampleMessageContent] {
        let photos = items.filter { $0.kind == .photo }.map(\.id)
        var contents: [SampleMessageContent] = []
        if canViewOnce, isViewOnce {
            contents.append(.viewOncePhoto(photos[0], isOpened: false))
        } else if photos.count == 1 {
            contents.append(.photo(photos[0]))
        } else if photos.count > 1 {
            contents.append(.album(photos))
        }
        for item in items {
            if case .video(let length) = item.kind {
                contents.append(.video(item.id, length: length ?? .zero, transfer: .complete))
            }
        }
        let words = caption.trimmingCharacters(in: .whitespacesAndNewlines)
        if !words.isEmpty, !contents.isEmpty {
            contents.append(.text(words))
        }
        return contents
    }

    /// Takes out the item at `index`, while another stays; the one showing stays showing, or, where it was this one,
    /// the next shows, or the last.
    mutating func remove(at index: Int) {
        guard canRemove, items.indices.contains(index) else { return }
        items.remove(at: index)
        if index < current {
            current -= 1
        }
        current = min(current, max(items.count - 1, 0))
    }
}

/// Looking over photos and videos picked to send, before sending them: each full screen, swiped between; View Once
/// for one photo alone and HD over them; with more than one, the pictures in a strip, with Remove, under them; the
/// caption, which Return sends, beside Send; and who they go to. The last one left stays until it's sent, or Cancel
/// leaves. Editing stays in the app, and so does sending in full quality, which HD asks for. A conversation that keeps
/// its media in the app shows no options.
///
/// It fills the media-send template with a ``Carousel`` of ``LoadedImage``s, ``ActionTile``s for the options, the
/// gallery's thumbnail strip and an ``IconButton``, and a text field on the field surface.
struct MediaSendPage: View {
    @State private var send: MediaSend
    @FocusState private var isCaptionFocused: Bool
    private let onSend: ([SampleMessageContent]) -> Void

    @Environment(\.dismiss) private var dismiss
    @Environment(\.resolvedTheme) private var theme

    /// The sample's picks in `state`. The state sets the page up once, as it opens; the shell draws a state it switches
    /// to afresh, with `.id(state)`.
    init(state: MediaSendState) {
        _send = State(initialValue: MediaSend(state))
        onSend = { _ in }
    }

    /// `send`, as a conversation opens it, handing what goes to the conversation through `onSend`.
    init(send: MediaSend, onSend: @escaping ([SampleMessageContent]) -> Void) {
        _send = State(initialValue: send)
        self.onSend = onSend
    }

    var body: some View {
        MediaSendTemplate(itemCount: send.items.count, isProtected: send.isProtected) {
            Carousel(String("Photos and videos to send"), send.items, selection: $send.current) { item in
                LoadedImage(item.image, contentMode: .fit)
            }
        } options: { proxy in
            HStack(spacing: theme.spacing.small) {
                ForEach(send.options.enumerated(), id: \.element) { index, option in
                    switch option {
                    case .viewOnce:
                        ActionTile(
                            String("View Once"),
                            systemImage: "1.circle",
                            isOn: proxy.option(index, isOn: $send.isViewOnce)
                        )
                    case .highQuality:
                        ActionTile(String("HD"), systemImage: "sparkles", isOn: proxy.option(index, isOn: $send.isHD))
                    }
                }
            }
        } thumbnails: { proxy in
            if send.canRemove {
                HStack(spacing: theme.spacing.small) {
                    ThumbnailRow(
                        items: send.items,
                        selection: send.current,
                        side: theme.sizes.controlSide(.large),
                        spacing: theme.spacing.xSmall
                    ) { index in
                        send.current = index
                    }
                    IconButton(String("Remove"), systemImage: "trash") {
                        proxy.remove(at: send.current)
                    }
                }
            }
        } caption: { proxy in
            TextField(String("Add a caption"), text: $send.caption)
                .focused($isCaptionFocused)
                .fieldSurface(isFocused: isCaptionFocused)
                .onSubmit { proxy.send() }
        } recipients: {
            Text(verbatim: "To \(send.recipient.title)")
                .textRole(.secondary)
        } remove: { index in
            send.remove(at: index)
        } send: {
            onSend(send.contents)
            dismiss()
        }
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button(String("Cancel")) { dismiss() }
            }
        }
    }
}

#Preview("Media send") {
    PagePreview(.mediaSend) { (state: MediaSendState) in
        MediaSendPage(state: state)
    }
}
