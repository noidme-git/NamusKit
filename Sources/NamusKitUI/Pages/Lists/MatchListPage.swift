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
/// expiring as ``SampleMatch`` says unless someone writes; and the conversations, the newest first. Opening a match
/// marks it seen.
struct MatchList: Equatable {
    /// The moment the list is looked at.
    var now: Date
    private let matches: [SampleMatch]
    private var loadPhase: ContentPhase
    private var seen: Set<String> = []

    /// The matches in `state`, looked at `now`.
    init(_ state: MatchListState, now: Date) {
        self.now = now
        let everyone = SamplePeople.matches(at: now)
        matches = switch state {
        case .newMatches, .loading, .failed: everyone
        case .expiring: everyone + [SamplePeople.expiringMatch(at: now)]
        case .conversations: everyone.filter { !$0.messages.isEmpty }
        case .empty: []
        }
        loadPhase = switch state {
        case .loading: .loading
        case .failed: .failed
        case .newMatches, .expiring, .conversations, .empty: .loaded
        }
    }

    /// What the list shows: empty once loaded with no new match and no conversation.
    var phase: ContentPhase {
        loadPhase == .loaded && newMatches.isEmpty && conversations.isEmpty ? .empty : loadPhase
    }

    /// The matches nobody has written to yet whose day hasn't run out, the soonest to expire first.
    var newMatches: [SampleMatch] {
        matches
            .filter { $0.messages.isEmpty && $0.expiry > now }
            .sorted { $0.expiry < $1.expiry }
    }

    /// The conversations with matches, the one written to last first.
    var conversations: [SampleChat] {
        matches
            .filter { !$0.messages.isEmpty }
            .map(\.chat)
            .sorted { ($0.messages.last?.date ?? .distantPast) > ($1.messages.last?.date ?? .distantPast) }
    }

    /// Whether the person hasn't opened `match` yet.
    func isNew(_ match: SampleMatch) -> Bool {
        !seen.contains(match.id)
    }

    /// Marks the match `id` seen, as opening its profile does.
    mutating func see(_ id: String) {
        guard matches.contains(where: { $0.id == id }) else { return }
        seen.insert(id)
    }

    /// The match `id`, to open its conversation, empty for a new one, marked seen as it opens; nil where there's none.
    mutating func open(_ id: String) -> SampleMatch? {
        guard let match = matches.first(where: { $0.id == id }) else { return nil }
        seen.insert(id)
        return match
    }

    /// Loads the list again after a failure.
    mutating func reload() {
        loadPhase = .loaded
    }
}

/// The person's matches: the new ones in a strip above the conversations, the soonest to expire first, each in a ring
/// that empties as its day runs out, with the time left in words, and See All, which shows them as profile tiles;
/// then the conversations, the one written to last first. A match nobody writes to within a day expires and leaves the
/// strip. A tap on a match or a conversation opens the conversation with the match.
///
/// It fills the list template with a ``SectionHeader`` and the matches' cards in the header: each an ``Avatar`` with a
/// progress ``AvatarRing``, the name and a ``CountdownText``; ``ThreadRow``s for the conversations; and
/// ``EmptyState``s for none and for a failure. The grid of new matches is a ``GridTemplate`` of ``ProfileTile``s.
struct MatchListPage: View {
    @State private var list: MatchList
    @State private var opened: Opened<SampleMatch>?
    @State private var showsAll = false

    /// The matches in `state`, looked at `now`. The state sets the page up once, as it opens; the shell draws a state
    /// it switches to afresh, with `.id(state)`.
    init(state: MatchListState, now: Date = .now) {
        _list = State(initialValue: MatchList(state, now: now))
    }

    var body: some View {
        ListTemplate(phase: list.phase) {
            if !list.conversations.isEmpty {
                Section {
                    ForEach(list.conversations) { chat in
                        ThreadRow(ChatInbox.summary(of: chat)) {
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
        .navigationTitle(Text(verbatim: "Matches"))
        .navigationDestination(item: $opened) { opened in
            MatchChatPage(match: opened.value, now: list.now)
        }
        .navigationDestination(isPresented: $showsAll) {
            NewMatchesGrid(list: $list)
        }
    }

    /// Opens the conversation with the match `id`.
    private func open(_ id: String) {
        opened = list.open(id).map(Opened.init)
    }
}

/// The new matches above the conversations: how many there are and See All, over each match's card, the soonest to
/// expire first, in a row that scrolls sideways.
private struct NewMatchesStrip: View {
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
                        Button {
                            onOpen(match)
                        } label: {
                            NewMatchCard(match: match, list: list)
                        }
                        .buttonStyle(.cardSurface)
                    }
                }
                .textMarkRoom(.vertical)
            }
            .scrollIndicators(.hidden)
            .scrollClipDisabled()
        }
    }
}

/// A new match's card: the picture in a ring of the share of the day left, in the warning's colour in the last hours,
/// then the name and the time left in words. VoiceOver reads the name and the time left; the ring says nothing the
/// words don't.
private struct NewMatchCard: View {
    let match: SampleMatch
    let list: MatchList

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.xxSmall) {
            Avatar(match.person.name, colorSeed: match.id, size: .large)
                .photo(match.person.firstVisiblePhoto(access: .unlocked))
                .ring(.progress(
                    match.timeLeftShare(at: list.now),
                    tone: match.isExpiring(at: list.now) ? .warning : .accent
                ))
                .viewAccessibility(.hidden)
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
}

/// Every new match as a profile tile, the soonest to expire first, "New" on those not opened yet. A tap opens the
/// person's profile.
struct NewMatchesGrid: View {
    @Binding var list: MatchList
    @State private var opened: String?

    var body: some View {
        GridTemplate(phase: list.newMatches.isEmpty ? .empty : .loaded) {
            ForEach(list.newMatches) { match in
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
