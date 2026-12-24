import Foundation
import NamusKitUI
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

/// A conversation with a match, as its page or the matches list keeps it: the conversation and the match. While nobody
/// has written, the match expires a day after it was made, and until then icebreakers are suggested for the field; the
/// match's voice prompt can be commented on, which quotes it. What it suggests is worked out for the moment the page is
/// drawn, which its ``schedule`` sets. Every change goes through the conversation's ``ChatThread``.
struct MatchChat: Equatable {
    /// The icebreakers suggested while nobody has written.
    static let icebreakers = [
        "What's your go-to weekend plan?", "Best street food you've had?", "Mountains or the sea?"
    ]

    /// The conversation with the match.
    var thread: ChatThread
    /// The match.
    let match: SampleMatch

    /// The conversation in `state`, as the sample stands at `now`.
    init(_ state: MatchChatState, now: Date) {
        let matches = SamplePeople.matches(at: now)
        switch state {
        case .newMatch, .commenting:
            self.init(match: matches.first { $0.id == "u103" } ?? matches[0])
        case .expiring:
            self.init(match: SamplePeople.expiringMatch(at: now))
        case .replied:
            self.init(match: SamplePeople.answeredMatch(at: now))
        }
        if state == .commenting {
            commentOnPrompt(at: now)
            thread.draft = "Same here! Best of three?"
        }
    }

    /// The conversation with `match`, as the matches list first holds it: its voice prompt open to comments.
    init(match: SampleMatch) {
        self.match = match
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

    /// When the page works out what it suggests again: as it shows, then as the match expires, while it waits.
    var schedule: MomentsSchedule {
        MomentsSchedule(moments: expiry.map { [$0] } ?? [])
    }

    /// What the match's own row draws: the match, whether it still waits, and its voice prompt's player.
    var intro: MatchIntroEntry {
        MatchIntroEntry(match: match, isWaiting: isWaiting, voice: thread.voice(promptID))
    }

    /// The icebreakers to suggest at `date`: while nobody has written and the match hasn't expired, and not while the
    /// person comments on the prompt.
    func suggestions(at date: Date) -> [String] {
        guard let expiry, date < expiry, thread.composing == .writing else { return [] }
        return Self.icebreakers
    }

    /// Puts the icebreaker at `index`, among those suggested at `date`, in the field.
    mutating func choose(_ index: Int, at date: Date) {
        let suggestions = suggestions(at: date)
        guard suggestions.indices.contains(index) else { return }
        thread.draft = suggestions[index]
    }

    /// Starts a comment on the match's voice prompt, at `date`, quoted over the field.
    mutating func commentOnPrompt(at date: Date) {
        thread.perform(.reply(promptID), at: date)
    }
}

/// A conversation with a match as it opens where nothing else keeps it, as the gallery opens it: the page keeps the
/// conversation itself, and draws the ``MatchChatScreen`` with it. The matches page opens the screen with the
/// conversation its list keeps instead, so what's written there is the list's.
struct MatchChatPage: View {
    @State private var chat: MatchChat

    /// The conversation in `state`, as the sample stands at `now`, drawn on the clock from then on. The state sets the
    /// page up once, as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: MatchChatState, now: Date = .now) {
        _chat = State(initialValue: MatchChat(state, now: now))
    }

    var body: some View {
        MatchChatScreen(chat: $chat)
    }
}

/// A conversation with a match, as every page that shows one draws it, with the conversation as whoever opened it
/// keeps it: their own row first, with their picture in a ring that empties as the match's day runs out, in the warning
/// tone in its last hours, the time left in words, and their voice prompt, which plays and takes a comment; then what
/// the two wrote. While nobody has written and the match lasts, icebreakers over the composer fill the field; they go
/// the moment the match expires. A comment on the prompt is quoted over the field, and in the item sent. The person in
/// the bar opens their profile.
///
/// It fills a ``ChatScreen`` with a ``PersonTitle``, an ``Avatar`` with a progress ``AvatarRing``, a
/// ``CountdownText``, a ``VoiceClipPlayer``, a button in the ``TextButtonStyle`` and ``SuggestionChips``.
struct MatchChatScreen: View {
    @Binding private var chat: MatchChat
    /// Whether the person opened the match's profile.
    @State private var showsProfile = false

    /// The conversation with a match, `chat`, kept by whoever opened it: everything written or played here changes it.
    init(chat: Binding<MatchChat>) {
        _chat = chat
    }

    var body: some View {
        let person = chat.match.person
        let intro = ChatScreenIntro(id: chat.promptID) {
            MatchIntro(entry: chat.intro) {
                chat.thread.perform($0, at: .now)
            } comment: {
                chat.commentOnPrompt(at: .now)
            }
            .equatable()
        }
        ChatScreen(thread: $chat.thread, intro: intro) {
            PersonTitle(
                person.name,
                image: person.firstVisiblePhoto(access: .unlocked),
                colorSeed: person.id,
                presence: person.presence
            ) {
                showsProfile = true
            }
        } accessory: {
            TimelineView(chat.schedule) { context in
                let suggestions = chat.suggestions(at: context.date)
                if !suggestions.isEmpty {
                    SuggestionChips(suggestions.map { Text(verbatim: $0) }) { index in
                        chat.choose(index, at: .now)
                    }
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

/// What a match's own row draws: the match, whether it still waits for someone to write, and its voice prompt's
/// player.
struct MatchIntroEntry: Equatable {
    /// The match.
    let match: SampleMatch
    /// Whether nobody has written yet, so the match still expires.
    let isWaiting: Bool
    /// The voice prompt's player.
    let voice: ChatVoice
}

/// A match's own row, over what the two wrote: their picture, in a ring of the share of the match's day left while
/// nobody has written; that the two matched, as a heading, with the time left in words; and their voice prompt, its
/// question over its player, with Comment. VoiceOver reads the row as a group: the heading, the time left, the
/// question, the player and Comment, each its own element; the ring says nothing the countdown doesn't.
///
/// It takes a plain ``MatchIntroEntry`` and compares by it alone, so what the person types, or an item sent, leaves it
/// as it is. Everything it does goes to the page through `perform` and `comment`.
struct MatchIntro: View, Equatable {
    let entry: MatchIntroEntry
    let perform: (ChatAction) -> Void
    let comment: () -> Void

    @Environment(\.resolvedTheme) private var theme

    nonisolated static func == (lhs: MatchIntro, rhs: MatchIntro) -> Bool {
        lhs.entry == rhs.entry
    }

    var body: some View {
        let match = entry.match
        VStack(spacing: theme.spacing.small) {
            MatchAvatar(match: match, isWaiting: entry.isWaiting)
            Text(verbatim: "You matched with \(match.person.name)")
                .textRole(.headline)
                .multilineTextAlignment(.center)
                .viewAccessibility(MatchIntroLook.headline)
            if entry.isWaiting {
                CountdownText(
                    until: match.expiry,
                    endedText: Text(verbatim: "Expired"),
                    warningBelow: .seconds(SampleMatch.warningBelow)
                )
            }
            prompt
        }
        .frame(maxWidth: .infinity)
        .padding(.vertical, theme.spacing.medium)
        .viewAccessibility(MatchIntroLook.accessibility)
    }

    /// The voice prompt: its question, its player, and Comment.
    private var prompt: some View {
        let id = entry.match.promptID
        let voice = entry.voice
        let prompt = entry.match.voicePrompt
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
                .buttonStyle(TextButtonStyle())
        }
        .padding(theme.spacing.small)
        .frame(maxWidth: .infinity, alignment: .leading)
        .surface(.card)
    }
}

/// What VoiceOver hears of a match's own row: pure value code.
enum MatchIntroLook {
    /// The row: a group whose heading, countdown, player and button keep their own elements.
    static let accessibility = ViewAccessibility(element: .container)
    /// That the two matched: the row's heading.
    static let headline = ViewAccessibility(traits: .isHeader)
}

#Preview("Match chat") {
    PagePreview(.matchChat) { (state: MatchChatState) in
        MatchChatPage(state: state)
    }
}
