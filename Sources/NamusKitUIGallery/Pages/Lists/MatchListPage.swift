import NamusKitUI
import SwiftUI

/// The states the matches page is shown in: new matches above the conversations; one of them in its last hours;
/// only conversations, no new matches; no matches at all; loading; and a load that failed.
enum MatchListState: PageState {
    case newMatches
    case expiring
    case conversations
    case empty
    case loading
    case failed

    static let gallery = MatchListState.newMatches
}

/// The person's matches as the page shows them at a moment: the new ones, which nobody has written to yet, each
/// expiring as ``SampleMatch`` says unless someone writes; and the conversations, the newest first. The page draws the
/// list at each moment of its ``schedule``, moving ``now`` on to it, and its grid with ``at(_:)``. Opening a match
/// marks it seen, and its conversation read. Each match's conversation is the list's: the page it opens changes it
/// through ``subscript(chat:)``, so a new match written to becomes a conversation, and every conversation opens again
/// as the person left it.
struct MatchList: Equatable {
    /// The moment the list is looked at.
    var now: Date
    /// Each match with its conversation, as its page last left it.
    private var chats: [MatchChat]
    /// The first item of each match's conversation the person hasn't read, by the match's identifier.
    private var firstUnread: [String: String]
    private var loadPhase: ContentPhase
    private var seen: Set<String> = []

    /// The matches in `state`, looked at `now`.
    init(_ state: MatchListState, now: Date) {
        self.now = now
        let everyone = SamplePeople.matches(at: now)
        let matches: [SampleMatch] = switch state {
        case .newMatches, .loading, .failed: everyone
        case .expiring: everyone + [SamplePeople.expiringMatch(at: now)]
        case .conversations: everyone.filter { !$0.messages.isEmpty }
        case .empty: []
        }
        chats = matches.map(MatchChat.init(match:))
        firstUnread = matches.reduce(into: [:]) { unread, match in
            unread[match.id] = match.firstUnread
        }
        loadPhase = switch state {
        case .loading: .loading
        case .failed: .failed
        case .newMatches, .expiring, .conversations, .empty: .loaded
        }
    }

    /// The list looked at `date`: the new matches whose day hasn't run out by then, and what that leaves to show.
    func at(_ date: Date) -> MatchList {
        var list = self
        list.now = date
        return list
    }

    /// When the page draws the list again: as it shows, then as each new match expires, the moment it leaves.
    var schedule: MomentsSchedule {
        MomentsSchedule(moments: chats.compactMap(\.expiry))
    }

    /// What the list shows: empty once loaded with no new match and no conversation.
    var phase: ContentPhase {
        loadPhase == .loaded && newMatches.isEmpty && conversations.isEmpty ? .empty : loadPhase
    }

    /// The matches nobody has written to yet whose day hasn't run out, the soonest to expire first.
    var newMatches: [SampleMatch] {
        chats
            .filter { $0.isWaiting && shows($0) }
            .map(\.match)
            .sorted { $0.expiry < $1.expiry }
    }

    /// The conversations with matches, the one written to last first, each unread from where the person stopped
    /// reading.
    var conversations: [ListedChat] {
        chats
            .filter { !$0.isWaiting }
            .map { ListedChat($0.thread, firstUnread: firstUnread[$0.match.id]) }
            .sorted { $0.isNewer(than: $1) }
    }

    /// Whether the person hasn't opened `match` yet.
    func isNew(_ match: SampleMatch) -> Bool {
        !seen.contains(match.id)
    }

    /// Marks the match `id` seen, as opening its profile does.
    mutating func see(_ id: String) {
        guard chats.contains(where: { $0.match.id == id }) else { return }
        seen.insert(id)
    }

    /// Opens the conversation with the match `id` where the person stopped reading, empty for a new one, with
    /// everything else as they left it: the match marked seen, and its conversation read. False where the list doesn't
    /// show it at ``now``: none by that identifier, or a new match whose day has run out.
    mutating func open(_ id: String) -> Bool {
        guard let index = chats.firstIndex(where: { $0.match.id == id }), shows(chats[index]) else { return false }
        seen.insert(id)
        chats[index].thread.reopen(unreadFrom: firstUnread.removeValue(forKey: id))
        return true
    }

    /// The conversation with the match `id` as its page changes it, through a binding, so its row and its next opening
    /// show what was done in it; nil where the list holds no such match.
    subscript(chat id: String) -> MatchChat? {
        get { chats.first { $0.match.id == id } }
        set {
            guard let newValue, let index = chats.firstIndex(where: { $0.match.id == id }) else { return }
            chats[index] = newValue
        }
    }

    /// Loads the list again after a failure.
    mutating func reload() {
        loadPhase = .loaded
    }

    /// Whether the list shows `chat` at ``now``: a conversation always, a new match until its day runs out.
    private func shows(_ chat: MatchChat) -> Bool {
        chat.expiry.map { $0 > now } ?? true
    }
}

/// The person's matches: the new ones in a strip above the conversations, the soonest to expire first, each in a ring
/// that empties as its day runs out, with the time left in words, and See All, which shows them as profile tiles;
/// then the conversations, the one written to last first. A match nobody writes to within a day expires and leaves the
/// strip at that moment. A tap on a match or a conversation opens the conversation with the match, read.
///
/// It fills the list template, drawn again at each moment of the list's ``MomentsSchedule``, with a ``SectionHeader``
/// and the matches' cards in the header: each an ``Avatar`` with a progress ``AvatarRing``, the name and a
/// ``CountdownText``; ``ThreadRow``s for the conversations; and ``EmptyState``s for none and for a failure. The grid of
/// new matches is a ``GridTemplate`` of ``ProfileTile``s. A conversation opens as a ``MatchChatScreen`` over the
/// list's own.
struct MatchListPage: View {
    @State private var list: MatchList
    /// The identifier of the match whose conversation is open over the list; nil while none is.
    @State private var opened: String?
    @State private var showsAll = false

    /// The matches in `state`, made at `now`, the real moment by default, from which the page's timeline draws them
    /// as time passes. The state sets the page up once, as it opens; the shell draws a state it switches to afresh,
    /// with `.id(state)`.
    init(state: MatchListState, now: Date = .now) {
        _list = State(initialValue: MatchList(state, now: now))
    }

    var body: some View {
        ListTemplate(phase: list.phase) {
            if !list.conversations.isEmpty {
                Section {
                    ForEach(list.conversations) { chat in
                        ThreadRow(chat.summary()) {
                            open(chat.id)
                        }
                    }
                } header: {
                    Text(verbatim: "Conversations")
                }
            }
        } header: {
            if !list.newMatches.isEmpty {
                NewMatchesStrip(list: list) { match in
                    open(match.id)
                } seeAll: {
                    showsAll = true
                }
            }
        } empty: {
            EmptyState(
                Text(verbatim: "No matches yet"),
                systemImage: "heart",
                description: Text(verbatim: "When someone you like likes you back, you'll find each other here.")
            ) {
                NavigationLink {
                    DiscoveryPage(state: .deck)
                } label: {
                    Text(verbatim: "Discover People")
                }
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your matches"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                list.reload()
            }
        }
        .background {
            // The timeline moves the list on to each moment, and holds none of it: on iOS a `List` drawn inside a
            // timeline with moments to come loops in layout as its rows' own timelines update.
            TimelineView(list.schedule) { context in
                Color.clear.onChange(of: context.date, initial: true) { _, moment in
                    list.now = moment
                }
            }
        }
        .navigationTitle(Text(verbatim: "Matches"))
        .navigationDestination(item: $opened) { id in
            if let chat = Binding($list[chat: id]) {
                MatchChatScreen(chat: chat)
            }
        }
        .navigationDestination(isPresented: $showsAll) {
            NewMatchesGrid(list: $list)
        }
    }

    /// Opens the conversation with the match `id`, as the list stands at its moment.
    private func open(_ id: String) {
        if list.open(id) {
            opened = id
        }
    }
}

/// The new matches above the conversations: how many there are and See All, over each match's card, the soonest to
/// expire first, in a row that scrolls sideways.
struct NewMatchesStrip: View {
    let list: MatchList
    let onOpen: (SampleMatch) -> Void
    let seeAll: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            SectionHeader(
                Text(verbatim: "New matches"),
                count: list.newMatches.count,
                actionTitle: Text(verbatim: "See All"),
                action: seeAll
            )
            ScrollView(.horizontal) {
                HStack(alignment: .top, spacing: theme.spacing.medium) {
                    ForEach(list.newMatches) { match in
                        NewMatchCard(match: match) {
                            onOpen(match)
                        }
                    }
                }
                .textMarkRoom(.vertical)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// A new match's card, a button that opens the conversation with them: their picture in a ring of the share of the
/// day left, then the name and the time left in words. VoiceOver reads the card as one button, the name then the time
/// left; the ring says nothing the words don't.
struct NewMatchCard: View {
    let match: SampleMatch
    let onOpen: () -> Void

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        Button(action: onOpen) {
            VStack(spacing: theme.spacing.xxSmall) {
                MatchAvatar(match: match)
                Text(verbatim: match.person.name)
                    .textRole(.headline)
                    .lineLimit(1)
                CountdownText(
                    until: match.expiry,
                    endedText: Text(verbatim: "Expired"),
                    warningBelow: .seconds(SampleMatch.warningBelow)
                )
            }
            .padding(theme.spacing.small)
        }
        .buttonStyle(.cardSurface)
    }
}

/// A match's picture, in a ring of the share of its day left while it waits for someone to write, in the warning's
/// tone in its last hours; once anyone has written, the picture alone. The ring is drawn again as the countdown beside
/// it is, each minute counted back from the expiry and as the last hours start, so the two always agree, and it's
/// empty once the day is over. The matches page's cards and a match's conversation both draw it. VoiceOver skips it:
/// the name and the countdown beside it say who and how long.
struct MatchAvatar: View {
    let match: SampleMatch
    /// Whether the match still waits for someone to write, so its ring counts down: true until anyone has.
    var isWaiting = true

    var body: some View {
        if isWaiting {
            TimelineView(
                CountdownSchedule(end: match.expiry, step: .minute, warning: SampleMatch.warningBelow)
            ) { context in
                picture.ring(.progress(
                    match.timeLeftShare(at: context.date),
                    tone: match.isExpiring(at: context.date) ? .warning : .accent
                ))
            }
            .viewAccessibility(.hidden)
        } else {
            picture
                .viewAccessibility(.hidden)
        }
    }

    /// The match's picture, or their initials where there's none.
    private var picture: DecoratedAvatar {
        Avatar(match.person.name, colorSeed: match.id, size: .large)
            .photo(match.person.firstVisiblePhoto(access: .unlocked))
    }
}

/// Every new match as a profile tile, the soonest to expire first, "New" on those not opened yet, drawn at each moment
/// of the list's schedule, so a match leaves the grid as its day runs out. A tap opens the person's profile.
struct NewMatchesGrid: View {
    @Binding var list: MatchList
    @State private var opened: String?

    var body: some View {
        TimelineView(list.schedule) { context in
            let shown = list.at(context.date)
            GridTemplate(phase: shown.newMatches.isEmpty ? .empty : .loaded) {
                ForEach(shown.newMatches) { match in
                    ProfileTile(match.person.summary(photoAccess: .unlocked), isNew: list.isNew(match)) {
                        list.see(match.id)
                        opened = match.id
                    }
                }
            } empty: {
                EmptyState(
                    Text(verbatim: "No new matches"),
                    systemImage: "heart",
                    description: Text(verbatim: "Matches nobody has written to yet show here for a day.")
                )
            }
        }
        .navigationTitle(Text(verbatim: "New matches"))
        .navigationDestination(item: $opened) { id in
            ProfileDetailPage(state: .accepted, person: SamplePeople.person(id))
        }
    }
}

#Preview("Matches") {
    PagePreview(.matchList) { (state: MatchListState) in
        MatchListPage(state: state)
    }
}
