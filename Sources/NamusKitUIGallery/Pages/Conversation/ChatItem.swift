import NamusKitUI
import SwiftUI

/// One item of a conversation in its author's bubble, at its place in its run: what it holds, who wrote it in a group,
/// what it answers, how far it got and its reactions. A swipe from its leading edge, or VoiceOver's Reply, answers
/// it; its menu replies, edits the person's own words, and starts selecting; while selecting, a tap ticks it. A tap on
/// the person's own reaction takes it back. Try Again shows where its entry says the person may send it again, never
/// on a failed status alone.
///
/// It takes a plain ``ChatEntry`` and compares by it alone, so what the person types, or a change to another item,
/// leaves it as it is. Everything it does goes to the page through `perform`.
struct ChatItem: View, Equatable {
    private let entry: ChatEntry
    private let onQuoteTap: (() -> Void)?
    private let perform: (ChatAction) -> Void

    /// The row of `entry`, whose quote a tap opens through `onQuoteTap`, and which asks the page through `perform`.
    init(entry: ChatEntry, onQuoteTap: (() -> Void)? = nil, perform: @escaping (ChatAction) -> Void) {
        self.entry = entry
        self.onQuoteTap = onQuoteTap
        self.perform = perform
    }

    nonisolated static func == (lhs: ChatItem, rhs: ChatItem) -> Bool {
        lhs.entry == rhs.entry
    }

    var body: some View {
        let message = entry.message
        let id = message.id
        Bubble(
            side: message.isMine ? .trailing : .leading,
            run: entry.run,
            date: message.date,
            status: message.status,
            flags: message.flags,
            sender: entry.author.map { BubbleSender(Text(verbatim: $0.title), colorSeed: $0.id) },
            forwarding: message.forwarding,
            quote: entry.quote,
            reactions: message.reactions,
            onQuoteTap: onQuoteTap,
            onReactionTap: { perform(.tapReaction(id, $0)) },
            onRetry: entry.canRetry ? { perform(.retry(id)) } : nil,
            content: { ChatItemContent(entry: entry, perform: perform) }
        )
        .confirmsOpeningLinks()
        .edgeSwipeAction(
            edge: .leading,
            systemImage: "arrowshape.turn.up.backward",
            label: Text(verbatim: "Reply")
        ) { _ in
            perform(.reply(id))
        }
        .contextMenu {
            Button(String("Reply"), systemImage: "arrowshape.turn.up.backward") { perform(.reply(id)) }
            if entry.canEdit {
                Button(String("Edit"), systemImage: "pencil") { perform(.edit(id)) }
            }
            Button(String("Select"), systemImage: "checkmark.circle") { perform(.select(id)) }
        }
        .selectableRow(
            isSelecting: entry.isSelecting,
            isSelected: Binding { entry.isSelected } set: { _ in perform(.toggleSelection(id)) }
        )
    }
}

/// What an item holds, drawn by the kit's part for it: words, a link with its preview, a photo, a video, an album, a
/// voice message, a file, a place, a live location, a person's details, a poll, or an offer's card, whose answers go
/// to the conversation; an answer to an offer shows as the text it's sent with.
private struct ChatItemContent: View {
    let entry: ChatEntry
    let perform: (ChatAction) -> Void

    var body: some View {
        let id = entry.message.id
        switch entry.message.content {
        case .text(let words):
            Text(verbatim: words)
        case .link(let words, let link):
            VStack(alignment: .leading) {
                if let summary = link.summary {
                    LinkCard(summary)
                }
                Text(Self.linked(words, address: link.address))
            }
        case .photo(let image):
            MediaThumbnail(ImageReference(id: image)) { perform(.open(id, index: 0)) }
                .aspectRatio(SampleChats.photoShape, contentMode: .fit)
        case .viewOncePhoto(_, let isOpened):
            MediaThumbnail(nil, viewOnce: isOpened ? .opened : .unopened) { perform(.open(id, index: 0)) }
        case .video(let image, let length, let transfer):
            MediaThumbnail(ImageReference(id: image), kind: .video(length: length), transfer: transfer) {
                perform(.open(id, index: 0))
            } onStartTransfer: {
                perform(.startTransfer(id))
            } onCancelTransfer: {
                perform(.cancelTransfer(id))
            } onRetryTransfer: {
                perform(.retryTransfer(id))
            }
            .aspectRatio(SampleChats.photoShape, contentMode: .fit)
        case .album(let images):
            MediaMosaic(
                images.enumerated().map { place, image in
                    GalleryItem(id: ChatMediaItem.id(of: id, at: place), image: ImageReference(id: image))
                }
            ) { index in
                perform(.open(id, index: index))
            }
        case .voice(let length):
            voice(length: length)
        case .document(let name, let detail, let transfer):
            FileCard(name, detail: Text(verbatim: detail), transfer: transfer) {
                perform(.open(id, index: 0))
            } onStartTransfer: {
                perform(.startTransfer(id))
            } onCancelTransfer: {
                perform(.cancelTransfer(id))
            } onRetryTransfer: {
                perform(.retryTransfer(id))
            }
        case .place(let name, let address):
            LocationCard(PlaceSummary(id: id, name: Text(verbatim: name), address: Text(verbatim: address))) {
                perform(.open(id, index: 0))
            }
        case .liveLocation(let until, let updated):
            LocationCard(
                PlaceSummary(id: id, name: Text(verbatim: entry.author?.title ?? "You")),
                sharing: .live(until: until, updated: updated)
            ) {
                perform(.open(id, index: 0))
            }
        case .contact(let contactID):
            let contact = SampleChats.contact(contactID)
            SharedContactCard(contact.title, colorSeed: contact.id, relation: contact.isSaved ? .known : .unknown) {
                perform(.open(id, index: 0))
            } onAction: { _ in
                perform(.open(id, index: 0))
            }
        case .poll(let poll):
            PollCard(
                Text(verbatim: poll.question),
                options: poll.options.map { option in
                    PollOption(
                        id: option.id, title: Text(verbatim: option.title), voteCount: option.votes,
                        isChosen: option.isChosen
                    )
                },
                total: poll.total
            ) { perform(.vote(id, $0)) }
        case .offer(let step):
            if let offer = entry.offer {
                OfferCard(offer) { answer in
                    perform(.respond(id, answer))
                }
            } else {
                Text(verbatim: step.text)
            }
        }
    }

    /// The voice message's player, with its speaker in a group.
    private func voice(length: Duration) -> some View {
        let id = entry.message.id
        return VoiceClipPlayer(
            levels: SampleChats.voiceLevels,
            duration: length,
            state: entry.voice.state,
            position: Binding { entry.voice.position } set: { perform(.seek(id, $0)) },
            rate: Binding { entry.voice.rate } set: { perform(.rate(id, $0)) },
            isPlayed: entry.voice.isPlayed,
            speaker: entry.author.map { Avatar($0.title, colorSeed: $0.id) }
        ) {
            perform(.play(id))
        } onPause: {
            perform(.pause(id))
        }
    }

    /// `words` with `address` in them made a link, which asks before it opens.
    static func linked(_ words: String, address: String) -> AttributedString {
        var text = AttributedString(words)
        if let range = text.range(of: address), let url = URL(string: address) {
            text[range].link = url
        }
        return text
    }
}
