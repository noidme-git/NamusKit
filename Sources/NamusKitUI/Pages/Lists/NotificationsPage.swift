import SwiftUI

/// The states the notifications are shown in: some unread; all read; none; offline with those it last had; a failed
/// load; and loading.
enum NotificationsState: PageState {
    case unread
    case allRead
    case empty
    case offline
    case failed
    case loading

    static let gallery = NotificationsState.unread
}

/// The entries from one stretch of time, under its title.
struct NotificationSection: Identifiable, Equatable {
    /// The section's title, which names it.
    let id: String
    /// Its entries, newest first.
    let entries: [SampleNotification]
}

/// The person's notifications, as the page keeps them: each entry, read or not, until it's deleted. A value the page
/// keeps; every open, delete and Mark All as Read goes through it.
struct NotificationFeed: Equatable {
    /// How far back the Today section reaches: a day.
    static let today: TimeInterval = 24 * 3_600

    /// Every entry, newest first.
    private(set) var entries: [SampleNotification]
    private var loadPhase = ContentPhase.loaded
    private let now: Date

    /// The notifications in `state`, at `now`.
    init(_ state: NotificationsState, now: Date) {
        self.now = now
        var entries = SamplePeople.notifications(at: now)
        switch state {
        case .unread:
            break
        case .allRead:
            entries = entries.map { entry in
                var entry = entry
                entry.isUnread = false
                return entry
            }
        case .empty:
            entries = []
        case .offline:
            loadPhase = .offline(lastUpdated: now.addingTimeInterval(-10 * 60))
        case .failed:
            loadPhase = .failed
        case .loading:
            loadPhase = .loading
        }
        self.entries = entries
    }

    /// The entries from the last day under Today, and the rest under Earlier, each newest first; a section with none
    /// is left out.
    var sections: [NotificationSection] {
        let newest = entries.sorted { $0.date > $1.date }
        let cutoff = now.addingTimeInterval(-Self.today)
        return [
            NotificationSection(id: "Today", entries: newest.filter { $0.date > cutoff }),
            NotificationSection(id: "Earlier", entries: newest.filter { $0.date <= cutoff })
        ]
        .filter { !$0.entries.isEmpty }
    }

    /// How many entries are unread.
    var unreadCount: Int {
        entries.filter(\.isUnread).count
    }

    /// What the page shows: the entries, its empty state with none, or the load's phase.
    var phase: ContentPhase {
        switch loadPhase {
        case .loaded, .offline: entries.isEmpty ? .empty : loadPhase
        case .loading, .empty, .failed: loadPhase
        }
    }

    /// Reads the entry with the identifier `id`, as opening it does.
    mutating func open(_ id: String) {
        guard let index = entries.firstIndex(where: { $0.id == id }) else { return }
        entries[index].isUnread = false
    }

    /// Deletes the entry with the identifier `id`.
    mutating func delete(_ id: String) {
        entries.removeAll { $0.id == id }
    }

    /// Reads every entry.
    mutating func markAllRead() {
        for index in entries.indices {
            entries[index].isUnread = false
        }
    }

    /// Loads the notifications again, after a failure.
    mutating func reload() {
        loadPhase = .loaded
    }
}

/// What happened, newest first, under Today and Earlier: who or what each entry is about, its sentence, when, a
/// picture where there's one, and a mark while it's unread. An entry opens what it's about: a person's profile, the
/// requests, or the person's own profile. Mark All as Read is in the toolbar.
///
/// It fills the list template with ``NotificationRow``s, each led by an ``Avatar`` with the person's photo where it
/// may show, an ``AvatarStack`` for several people or an ``IconTile`` for the app's own news, and ``EmptyState``s for
/// none and for a failure.
struct NotificationsPage: View {
    @State private var feed: NotificationFeed
    @State private var opened: SampleNotificationTarget?

    /// The notifications in `state`, at `now`. The state sets the page up once, as it opens; the shell draws a state it
    /// switches to afresh, with `.id(state)`.
    init(state: NotificationsState, now: Date = .now) {
        _feed = State(initialValue: NotificationFeed(state, now: now))
    }

    var body: some View {
        ListTemplate(phase: feed.phase) {
            ForEach(feed.sections) { section in
                Section {
                    ForEach(section.entries) { entry in
                        NotificationsRow(entry: entry) {
                            feed.open(entry.id)
                            opened = entry.target
                        } delete: {
                            feed.delete(entry.id)
                        }
                    }
                } header: {
                    Text(verbatim: section.id)
                }
            }
        } empty: {
            EmptyState(
                Text(verbatim: "No notifications"),
                systemImage: "bell",
                description: Text(verbatim: "When someone sends you interest or accepts yours, you'll see it here.")
            )
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load your notifications"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                feed.reload()
            }
        }
        .navigationTitle(Text(verbatim: "Notifications"))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button(String("Mark All as Read"), systemImage: "envelope.open") {
                    feed.markAllRead()
                }
                .disabled(feed.unreadCount == 0)
            }
        }
        .navigationDestination(item: $opened) { target in
            switch target {
            case .profile(let id, let state): ProfileDetailPage(state: state, person: SamplePeople.person(id))
            case .requests(let state): RequestsPage(state: state)
            case .ownProfile: ProfileEditPage(state: .editing)
            }
        }
    }
}

/// One entry's row: who or what it's about at its leading edge, its sentence, when, its picture and its unread mark.
struct NotificationsRow: View {
    /// The entry.
    let entry: SampleNotification
    /// What opening it does.
    let open: () -> Void
    /// What deleting it does.
    let delete: () -> Void

    var body: some View {
        NotificationRow(
            Text(verbatim: entry.sentence),
            id: entry.id,
            date: entry.date,
            isUnread: entry.isUnread,
            thumbnail: entry.thumbnail
        ) {
            switch entry.subject {
            case .person(let id):
                let person = SamplePeople.person(id)
                Avatar(person.name, colorSeed: person.id)
                    .photo(person.firstVisiblePhoto(access: .locked))
            case .people(let ids, let total):
                AvatarStack(
                    ids.map { Avatar(SamplePeople.person($0).name, colorSeed: $0, size: .small) },
                    maximum: ids.count,
                    total: total
                )
            case .app(let systemImage):
                IconTile(Icon(systemImage: systemImage), fill: .accent)
            }
        } onOpen: {
            open()
        } onDelete: {
            delete()
        }
    }
}

#Preview("Notifications") {
    PagePreview(.notifications) { (state: NotificationsState) in
        NotificationsPage(state: state)
    }
}
