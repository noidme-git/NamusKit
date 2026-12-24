import NamusKitUI
import SwiftUI

/// The messenger's search: chats found by their names and messages by their words, in sections under the All, Chats
/// and Messages scopes, and before anything is typed, the recent searches, each run again with a tap or removed with
/// its button, or all cleared after asking. Opening a result keeps the search among the recent ones and opens its
/// conversation where the person stopped reading, as they left it; what's done in it stays the search's, so the next
/// search finds what was sent. A message found opens its chat that way too, not at the message: the conversation
/// template opens only at its unread line or the newest item.
///
/// It fills the search template with ``ThreadRow``s, a chat's as the inbox shows it and a message's with the message in
/// place of the chat's last; ``SectionHeader``s that count what each section found and offer See All past the first
/// three; ``SearchSuggestionRow``s for the recent searches; and an ``EmptyState`` where nothing is found. The sample
/// searches as soon as the words change: its typing state is the moment before it has. A conversation opens as a
/// ``ConversationScreen`` over the search's own.
struct SearchPage: View {
    @State private var search: ChatSearch
    /// The identifier of the conversation open over the search; nil while none is.
    @State private var opened: String?
    @State private var isClearing = false
    @Environment(\.locale) private var locale

    /// The search in `state`, through the chats as they are at `now`. The state sets the page up once, as it opens; the
    /// shell draws a state it switches to afresh, with `.id(state)`.
    init(state: SearchState, now: Date = .now) {
        _search = State(initialValue: ChatSearch(state, now: now))
    }

    var body: some View {
        let results = search.results(locale: locale)
        SearchTemplate(
            text: $search.query,
            scope: $search.scope,
            scopes: ChatSearchScope.allCases,
            scopeTitle: Self.title(of:),
            prompt: Text(verbatim: "Search chats and messages"),
            phase: search.phase(locale: locale)
        ) {
            if search.shows(.chats), !results.chats.isEmpty {
                Section {
                    ForEach(search.shown(results.chats)) { chat in
                        ThreadRow(chat.summary()) {
                            open(chat.id)
                        }
                    }
                } header: {
                    header(.chats, of: results.chats)
                }
            }
            if search.shows(.messages), !results.messages.isEmpty {
                Section {
                    ForEach(search.shown(results.messages)) { hit in
                        ThreadRow(hit.chat.summary(showing: hit.message)) {
                            open(hit.chat.id)
                        }
                    }
                } header: {
                    header(.messages, of: results.messages)
                }
            }
        } suggestions: {
            if !search.recents.isEmpty {
                Section {
                    ForEach(search.recents.enumerated(), id: \.element) { index, recent in
                        SearchSuggestionRow(
                            recent,
                            kind: .recent,
                            index: index,
                            onDelete: { search.removeRecent(at: index) },
                            onChoose: { search.choose(recentAt: index) }
                        )
                    }
                } header: {
                    SectionHeader(Text(verbatim: "Recent Searches"), actionTitle: Text(verbatim: "Clear")) {
                        isClearing = true
                    }
                }
            }
        } noResults: {
            EmptyState(
                Text(verbatim: "No results"),
                systemImage: "magnifyingglass",
                description: Text(verbatim: "Check the spelling, or search for a name or a few words from a message.")
            )
        }
        .navigationTitle(Text(verbatim: "Search"))
        .navigationDestination(item: $opened) { id in
            if let thread = Binding($search[conversation: id]) {
                ConversationScreen(thread: thread)
            }
        }
        .confirmationDialog(String("Clear recent searches?"), isPresented: $isClearing, titleVisibility: .visible) {
            Button(String("Clear Recent Searches"), role: .destructive) {
                search.clearRecents()
            }
            Button(String("Cancel"), role: .cancel) {}
        }
    }

    /// The header of `section`: its name, how many it found, and See All where it shows fewer than it found.
    private func header<Hit>(_ section: ChatSearchSection, of hits: [Hit]) -> SectionHeader {
        let hasMore = search.hasMore(hits)
        return SectionHeader(
            Text(verbatim: section.title),
            count: hits.count,
            actionTitle: hasMore ? Text(verbatim: "See All") : nil,
            action: hasMore ? { search.seeAll(section) } : nil
        )
    }

    /// The name of `scope` in the scope bar.
    private static func title(of scope: ChatSearchScope) -> Text {
        Text(verbatim: scope.title)
    }

    /// Keeps the search among the recent ones and opens the chat `id`.
    private func open(_ id: String) {
        if search.open(id) {
            opened = id
        }
    }
}

#Preview("Search") {
    PagePreview(.search) { (state: SearchState) in
        SearchPage(state: state)
    }
}
