import Foundation
import NamusKitUI

/// The states the messenger's search is shown in: the recent searches before anything is typed; a search the sample
/// is still running; chats and messages found; every message found, in the Messages scope; and nothing found.
enum SearchState: PageState {
    case recent
    case typing
    case results
    case messages
    case noResults

    static let gallery = SearchState.results
}

/// What a search looks through: everything, the chats' names, or the messages' words.
enum ChatSearchScope: CaseIterable, Hashable, Sendable {
    case all
    case chats
    case messages

    /// The scope's name in the scope bar.
    var title: String {
        switch self {
        case .all: "All"
        case .chats: "Chats"
        case .messages: "Messages"
        }
    }
}

/// The sections a search's results show in.
enum ChatSearchSection: Hashable, Sendable {
    case chats
    case messages

    /// The section's heading.
    var title: String {
        switch self {
        case .chats: "Chats"
        case .messages: "Messages"
        }
    }

    /// The scope that shows the section alone, all of it.
    var scope: ChatSearchScope {
        switch self {
        case .chats: .chats
        case .messages: .messages
        }
    }
}

/// A message a search found, with the chat it's in.
struct ChatSearchMessage: Equatable, Identifiable {
    /// The chat the message is in.
    let chat: ListedChat
    /// The message.
    let message: SampleMessage

    /// The message's identity among everything found: its chat's and its own, since what two chats sent can share an
    /// identifier.
    var id: [String] {
        [chat.id, message.id]
    }
}

/// What a search found: the chats whose names hold every word typed, in the sample's order, and the messages whose
/// words do, newest first.
struct ChatSearchResults: Equatable {
    /// The chats found.
    let chats: [ListedChat]
    /// The messages found, newest first.
    let messages: [ChatSearchMessage]
}

/// The messenger's search as the page keeps it: what's typed, the scope, the recent searches, whether the sample is
/// still searching, and the chats it looks through, each as its page last left it. A value the page keeps, so its
/// rules are checked without drawing it; an opened chat's page changes it through ``subscript(conversation:)``.
struct ChatSearch: Equatable {
    /// The most a section shows under All, before its See All.
    static let previewCount = 3
    /// The most recent searches kept.
    static let recentLimit = 5

    /// What's typed in the search field. The sample searches as soon as it changes, so a change ends a search still
    /// running.
    var query: String {
        didSet {
            if query != oldValue {
                isSearching = false
            }
        }
    }

    /// What the search looks through.
    var scope = ChatSearchScope.all
    /// The searches whose results people opened, the latest first.
    private(set) var recents = ["trail map", "itinerary", "Anita"]
    /// Whether the sample is still searching for what's typed.
    private var isSearching = false
    /// The chats searched, each as its page last left it.
    private var chats: [ListedChat]

    /// The search in `state`, through the chats as they are at `now`.
    init(_ state: SearchState, now: Date) {
        chats = SampleChats.chats(at: now).map(ListedChat.init)
        query = ""
        switch state {
        case .recent:
            break
        case .typing:
            query = "fa"
            isSearching = true
        case .results:
            query = "fair"
        case .messages:
            query = "sunday"
            scope = .messages
        case .noResults:
            query = "zebra"
        }
    }

    /// What the search found for what's typed, folded as `locale`'s language folds it: nothing while only spaces are
    /// typed.
    func results(locale: Locale) -> ChatSearchResults {
        let search = SearchQuery(query, locale: locale)
        guard search.isSearching else { return ChatSearchResults(chats: [], messages: []) }
        let messages = chats.flatMap { chat in
            chat.thread.messages.compactMap { message in
                message.content.excerpt.flatMap { words in
                    search.finds([words]) ? ChatSearchMessage(chat: chat, message: message) : nil
                }
            }
        }
        return ChatSearchResults(
            chats: chats.filter { search.finds([$0.thread.subject.title]) },
            messages: messages.sorted { $0.message.date > $1.message.date }
        )
    }

    /// What the page shows of the search: the recent searches, loaded, while nothing is typed; loading while the
    /// sample still searches; empty where the scope shows nothing it found; and loaded otherwise.
    func phase(locale: Locale) -> ContentPhase {
        guard !query.allSatisfy(\.isWhitespace) else { return .loaded }
        guard !isSearching else { return .loading }
        let results = results(locale: locale)
        let found = (shows(.chats) && !results.chats.isEmpty) || (shows(.messages) && !results.messages.isEmpty)
        return found ? .loaded : .empty
    }

    /// Whether the scope shows `section`: All shows both.
    func shows(_ section: ChatSearchSection) -> Bool {
        scope == .all || scope == section.scope
    }

    /// What a section shows of its `hits`: under All, the first few; in its own scope, all of them.
    func shown<Hit>(_ hits: [Hit]) -> [Hit] {
        scope == .all ? Array(hits.prefix(Self.previewCount)) : hits
    }

    /// Whether a section holds more `hits` than it shows, so its header offers See All.
    func hasMore<Hit>(_ hits: [Hit]) -> Bool {
        shown(hits).count < hits.count
    }

    /// Shows every hit of `section`, in its own scope.
    mutating func seeAll(_ section: ChatSearchSection) {
        scope = section.scope
    }

    /// Opens the chat `id`, as a result does, where the person stopped reading, with everything else as they left it,
    /// and reads it, keeping the search among the recent ones; false where the search holds no such chat.
    mutating func open(_ id: String) -> Bool {
        guard let index = chats.firstIndex(where: { $0.id == id }) else { return false }
        remember()
        chats[index].open()
        return true
    }

    /// The chat `id` as its page changes it, through a binding, so the next search and its next opening show what
    /// was done in it; nil where the search holds no such chat.
    subscript(conversation id: String) -> ChatThread? {
        get { chats.first { $0.id == id }?.thread }
        set {
            guard let newValue, let index = chats.firstIndex(where: { $0.id == id }) else { return }
            chats[index].thread = newValue
        }
    }

    /// Keeps what's typed, trimmed, first among the recent searches, as people open one of its results: once,
    /// whatever its case, and no more than the limit; nothing while only spaces are typed.
    mutating func remember() {
        let words = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return }
        recents.removeAll { $0.caseInsensitiveCompare(words) == .orderedSame }
        recents.insert(words, at: 0)
        recents = Array(recents.prefix(Self.recentLimit))
    }

    /// Runs the recent search at `index` again.
    mutating func choose(recentAt index: Int) {
        guard recents.indices.contains(index) else { return }
        query = recents[index]
    }

    /// Takes the recent search at `index` away.
    mutating func removeRecent(at index: Int) {
        guard recents.indices.contains(index) else { return }
        recents.remove(at: index)
    }

    /// Takes every recent search away.
    mutating func clearRecents() {
        recents.removeAll()
    }
}
