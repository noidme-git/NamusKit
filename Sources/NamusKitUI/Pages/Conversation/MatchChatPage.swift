import Foundation
import SwiftUI

/// The states a conversation with a match is shown in: a new match nobody has written to; the person commenting on
/// the match's voice prompt; a new match in its last hours; and once the two have written.
enum MatchChatState: PageState {
    case newMatch
    case commenting
    case expiring
    case replied

    static let gallery = MatchChatState.newMatch
}

/// A conversation with a match, as its page keeps it: the conversation, the match, and the moment it's looked at.
/// While nobody has written, the match expires a day after it was made, and icebreakers are suggested for the field;
/// the match's voice prompt can be commented on, which quotes it. Every change goes through the conversation's
/// ``ChatThread``.
struct MatchChat: Equatable {
    /// The icebreakers suggested while nobody has written.
    static let icebreakers = [
        "What's your go-to weekend plan?", "Best street food you've had?", "Mountains or the sea?"
    ]

    /// The conversation with the match.
    var thread: ChatThread
    /// The match.
    let match: SampleMatch
    /// The moment the conversation is looked at.
    var now: Date

    /// The conversation in `state`, at `now`.
    init(_ state: MatchChatState, now: Date) {
        let matches = SamplePeople.matches(at: now)
        switch state {
        case .newMatch, .commenting:
            self.init(match: matches.first { $0.id == "u103" } ?? matches[0], now: now)
        case .expiring:
            self.init(match: SamplePeople.expiringMatch(at: now), now: now)
        case .replied:
            self.init(match: SamplePeople.answeredMatch(at: now), now: now)
        }
        if state == .commenting {
            commentOnPrompt()
            thread.draft = "Same here! Best of three?"
        }
    }

    /// The conversation with `match`, as the matches page opens it, at `now`: its voice prompt open to comments.
    init(match: SampleMatch, now: Date) {
        self.match = match
        self.now = now
        thread = ChatThread(match.chat)
        let prompt = match.voicePrompt
        thread.outsideItems[match.promptID] = QuoteSummary(
            author: Text(verbatim: match.person.name),
            colorSeed: match.id,
            content: .available(kind: .voice(prompt.length), excerpt: Text(verbatim: prompt.question))
        )
    }

    /// The identity of the match's voice prompt, as a comment on it quotes it.
    var promptID: String {
        match.promptID
    }

    /// Whether nobody has written yet, so the match still expires.
    var isWaiting: Bool {
        thread.messages.isEmpty
    }

    /// When the match expires; nil once anyone has written.
    var expiry: Date? {
        isWaiting ? match.expiry : nil
    }

    /// The share of its day the match has left: what its ring fills to.
    var timeLeftShare: Double {
        match.timeLeftShare(at: now)
    }

    /// Whether the match is in its last hours, while nobody has written.
    var isExpiring: Bool {
        isWaiting && match.isExpiring(at: now)
    }

    /// The icebreakers to suggest: while nobody has written, and not while the person comments on the prompt.
    var suggestions: [String] {
        isWaiting && thread.composing == .writing ? Self.icebreakers : []
    }

    /// Puts the icebreaker at `index` in the field.
    mutating func choose(_ index: Int) {
        let suggestions = suggestions
        guard suggestions.indices.contains(index) else { return }
        thread.draft = suggestions[index]
    }

    /// Starts a comment on the match's voice prompt, quoted over the field.
    mutating func commentOnPrompt() {
        thread.perform(.reply(promptID), at: now)
    }
}

/// A conversation with a match: their own row first, with their picture in a ring that empties as the match's day
/// runs out, in the warning tone in its last hours, the time left in words, and their voice prompt, which plays and
/// takes a comment; then what the two wrote. While nobody has written, icebreakers over the composer fill the field. A
/// comment on the prompt is quoted over the field, and in the item sent. The person in the bar opens their profile.
///
/// It fills a ``ChatScreen`` with a ``PersonTitle``, an ``Avatar`` with a progress ``AvatarRing``, a
/// ``CountdownText``, a ``VoiceClipPlayer`` and ``SuggestionChips``.
struct MatchChatPage: View {
    @State private var chat: MatchChat
    /// Whether the person opened the match's profile.
    @State private var showsProfile = false

    /// The conversation in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: MatchChatState, now: Date = .now) {
        _chat = State(initialValue: MatchChat(state, now: now))
    }

    /// The conversation with `match`, as the matches page opens it, at `now`.
    init(match: SampleMatch, now: Date = .now) {
        _chat = State(initialValue: MatchChat(match: match, now: now))
    }

    var body: some View {
        let person = chat.match.person
        ChatScreen(thread: $chat.thread, introID: chat.promptID) {
            PersonTitle(
                person.name,
                image: person.firstVisiblePhoto(access: .unlocked),
                colorSeed: person.id,
                presence: person.presence
            ) {
                showsProfile = true
            }
        } intro: {
            MatchIntro(chat: chat) {
                chat.thread.perform($0, at: .now)
            } comment: {
                chat.commentOnPrompt()
            }
        } accessory: {
            let suggestions = chat.suggestions
            if !suggestions.isEmpty {
                SuggestionChips(suggestions.map { Text(verbatim: $0) }) { index in
                    chat.choose(index)
                }
            }
        } empty: {
            EmptyView()
        }
        .navigationTitle(Text(verbatim: person.name))
        .toolbarTitleDisplayMode(.inline)
        .navigationDestination(isPresented: $showsProfile) {
            ProfileDetailPage(state: .accepted, person: person)
        }
    }
}

/// A match's own row, over what the two wrote: their picture, in a ring of the share of the match's day left while
/// nobody has written; that the two matched, with the time left in words; and their voice prompt, its question over
/// its player, with Comment. VoiceOver reads the words, the player and the button; the ring says nothing the
/// countdown doesn't.
private struct MatchIntro: View {
    let chat: MatchChat
    let perform: (ChatAction) -> Void
    let comment: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let person = chat.match.person
        VStack(spacing: theme.spacing.small) {
            avatar
                .viewAccessibility(.hidden)
            Text(verbatim: "You matched with \(person.name)")
                .textRole(.headline)
                .multilineTextAlignment(.center)
            if let expiry = chat.expiry {
                CountdownText(
                    until: expiry,
                    endedText: Text(verbatim: "Expired"),
                    warningBelow: .seconds(SampleMatch.warningBelow)
                )
            }
            prompt
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, theme.spacing.medium)
        .accessibilityElement(children: .contain)
    }

    /// Their picture, ringed while the match waits for someone to write.
    @ViewBuilder
    private var avatar: some View {
        let person = chat.match.person
        let picture = Avatar(person.name, colorSeed: person.id, size: .large)
            .photo(person.firstVisiblePhoto(access: .unlocked))
        if chat.isWaiting {
            picture.ring(.progress(chat.timeLeftShare, tone: chat.isExpiring ? .warning : .accent))
        } else {
            picture
        }
    }

    /// The voice prompt: its question, its player, and Comment.
    private var prompt: some View {
        let id = chat.promptID
        let voice = chat.thread.voice(id)
        let prompt = chat.match.voicePrompt
        return VStack(alignment: .leading, spacing: theme.spacing.xSmall) {
            Text(verbatim: prompt.question)
                .textRole(.emphasis)
            VoiceClipPlayer(
                levels: SampleChats.voiceLevels,
                duration: prompt.length,
                state: voice.state,
                position: Binding { voice.position } set: { perform(.seek(id, $0)) },
                rate: Binding { voice.rate } set: { perform(.rate(id, $0)) },
                isPlayed: voice.isPlayed
            ) {
                perform(.play(id))
            } onPause: {
                perform(.pause(id))
            }
            Button(String("Comment"), systemImage: "text.bubble", action: comment)
        }
        .padding(theme.spacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
    }
}

#Preview("Match chat") {
    PagePreview(.matchChat) { (state: MatchChatState) in
        MatchChatPage(state: state)
    }
}
