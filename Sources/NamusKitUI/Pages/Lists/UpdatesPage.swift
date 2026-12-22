import SwiftUI

/// The states people's updates are shown in: some not seen yet; all seen; the person's own open, with how many people
/// viewed each; and someone's open, held part-way through.
enum UpdatesState: PageState {
    case unseen
    case seen
    case yours
    case paused

    static let gallery = UpdatesState.unseen
}

/// People's updates as the page keeps them: the person's own and everyone else's, which updates the person has seen,
/// and the viewer's place while it's open. A value the page keeps; every open, move, pause and close goes through it.
///
/// The sample plays nothing on its own: an update's progress stays where the state or a move left it, and a person
/// moves on with a tap. Moving on by itself waits for the owner's word on new motion.
struct UpdatesFeed: Equatable {
    /// The identifier of the person's own updates.
    static let ownID = "me"

    /// The person's own updates, then each other person's, each in the order they were posted.
    private let stories: [Story]
    /// What each update shows, by its identifier: its words on a colour, which VoiceOver reads as the update.
    let captions: [String: String]
    /// How many people viewed each of the person's own updates, by its identifier.
    private let viewerCounts: [String: Int]
    /// The updates the person has seen, by identifier: their own, and those shown to them.
    private var seen: Set<String>
    /// The stories the viewer goes through while it's open, as the list showed them when it opened.
    private(set) var viewing: [Story] = []
    /// The update the viewer shows; nil while it's closed.
    private(set) var position: Story.Position?
    /// How far the update showing has played, from 0 to 1.
    private(set) var progress = 0.0
    /// Whether the viewer holds the update showing, as a finger on it or VoiceOver asks.
    private(set) var isPaused = false

    /// The updates in `state`, posted in the hours before `now`.
    init(_ state: UpdatesState, now: Date) {
        func item(_ id: String, minutesAgo: Int) -> Story.Item {
            Story.Item(id: id, date: now.addingTimeInterval(Double(-minutesAgo * 60)))
        }
        func person(_ id: String, _ items: [Story.Item]) -> Story {
            let contact = SampleChats.contact(id)
            return Story(id: id, name: contact.name, photo: contact.photo, items: items)
        }
        stories = [
            Story(
                id: Self.ownID,
                name: "My update",
                items: [item("me-0", minutesAgo: 300), item("me-1", minutesAgo: 90)]
            ),
            person("c101", [item("c101-0", minutesAgo: 180), item("c101-1", minutesAgo: 40)]),
            person("c102", [item("c102-0", minutesAgo: 10)]),
            person("c103", [item("c103-0", minutesAgo: 150), item("c103-1", minutesAgo: 60)])
        ]
        captions = [
            "me-0": "Morning run done",
            "me-1": "New plants on the balcony",
            "c101-0": "Book fair, day two",
            "c101-1": "Found a first edition",
            "c102-0": "Rain on the hills",
            "c103-0": "Sunrise from the terrace",
            "c103-1": "Chai and a good book"
        ]
        viewerCounts = ["me-0": 12, "me-1": 3]
        seen = ["me-0", "me-1", "c101-0", "c103-0", "c103-1"]
        switch state {
        case .unseen:
            break
        case .seen:
            seen.formUnion(stories.flatMap(\.items).map(\.id))
        case .yours:
            open(Self.ownID)
        case .paused:
            open("c101")
            progress = 0.4
            isPaused = true
        }
    }

    /// The person's own updates.
    var own: Story {
        stories[0]
    }

    /// The other people with an update the person hasn't seen, the latest posted first.
    var recent: [Story] {
        others.filter { story in story.items.contains { !seen.contains($0.id) } }
    }

    /// The other people whose every update the person has seen, the latest posted first.
    var viewed: [Story] {
        others.filter { story in story.items.allSatisfy { seen.contains($0.id) } }
    }

    /// The ring round the face of the person with the identifier `id`: an arc for each of their updates, in the order
    /// posted, each seen or not.
    func ring(of id: Story.ID) -> AvatarRing {
        let items = stories.first { $0.id == id }?.items ?? []
        return .segments(seen: items.map { seen.contains($0.id) })
    }

    /// How many people viewed the update with the identifier `id`, where it's the person's own; nil for anyone else's.
    func viewers(of id: Story.Item.ID) -> Int? {
        viewerCounts[id]
    }

    /// How many people viewed the update the viewer shows, where it's the person's own; nil otherwise.
    var shownViewers: Int? {
        guard let position, let story = viewing.first(where: { $0.id == position.story }),
              story.items.indices.contains(position.item) else { return nil }
        return viewers(of: story.items[position.item].id)
    }

    /// When the latest of `story`'s updates was posted.
    func latest(of story: Story) -> Date {
        story.items.map(\.date).max() ?? .distantPast
    }

    /// Opens the viewer on the updates of the person with the identifier `id`, at the first the person hasn't seen, or
    /// their first where they've seen them all. The person's own open alone; anyone else's open among the others', as
    /// the list shows them.
    mutating func open(_ id: Story.ID) {
        viewing = id == Self.ownID ? [own] : recent + viewed
        let items = stories.first { $0.id == id }?.items ?? []
        let unseen = items.firstIndex { !seen.contains($0.id) } ?? 0
        show(Story.Position(story: id, item: unseen))
    }

    /// Shows the update at `position`, marking it seen, from its beginning, as a tap, a swipe or VoiceOver moves the
    /// viewer.
    mutating func show(_ position: Story.Position) {
        self.position = position
        progress = 0
        if let story = viewing.first(where: { $0.id == position.story }), story.items.indices.contains(position.item) {
            seen.insert(story.items[position.item].id)
        }
    }

    /// Holds the update showing, or plays it on, as the viewer asks.
    mutating func pause(_ isPaused: Bool) {
        self.isPaused = isPaused
    }

    /// Closes the viewer.
    mutating func close() {
        position = nil
        viewing = []
        progress = 0
        isPaused = false
    }

    /// Everyone's updates but the person's own, the latest posted first.
    private var others: [Story] {
        stories.dropFirst().sorted { latest(of: $0) > latest(of: $1) }
    }
}

/// People's updates: the person's own first, then those with something new, then those seen, each person under a ring
/// of an arc for each update, filled until it's seen; opening one shows their updates full screen, from the first not
/// seen yet.
///
/// It fills the list template with a section for each, each person an ``UpdatesRow``. Opening one presents a
/// ``StoryViewer`` full screen, which marks each update seen as it shows; the person's own updates show how many people
/// viewed each, under them. Nothing moves on by itself: the sample keeps no clock.
struct UpdatesPage: View {
    @State private var feed: UpdatesFeed
    private let now: Date

    /// The updates in `state`, posted before `now`. The state sets the page up once, as it opens; the shell draws a
    /// state it switches to afresh, with `.id(state)`.
    init(state: UpdatesState, now: Date = .now) {
        self.now = now
        _feed = State(initialValue: UpdatesFeed(state, now: now))
    }

    var body: some View {
        ListTemplate {
            Section {
                row(feed.own)
            }
            if !feed.recent.isEmpty {
                Section {
                    ForEach(feed.recent) { row($0) }
                } header: {
                    Text(verbatim: "Recent updates")
                }
            }
            if !feed.viewed.isEmpty {
                Section {
                    ForEach(feed.viewed) { row($0) }
                } header: {
                    Text(verbatim: "Viewed updates")
                }
            }
        }
        .navigationTitle(Text(verbatim: "Updates"))
        .presentsFullScreen(isPresented: Binding { feed.position != nil } set: { if !$0 { feed.close() } }) {
            feed.close()
        } content: {
            UpdatesViewer(feed: $feed)
        }
    }

    /// The row of `story`'s person, which opens their updates.
    private func row(_ story: Story) -> some View {
        UpdatesRow(story: story, ring: feed.ring(of: story.id), latest: feed.latest(of: story), now: now) {
            feed.open(story.id)
        }
    }
}

/// A person's row on the updates list: their face, ringed by an arc for each of their updates, their name, and how long
/// before the page opened they last posted, as ``TimestampText`` writes a relative time; it opens their updates.
///
/// A ``ListRow`` as a button's label, their ``Avatar`` ringed by ``AvatarRing/segments(seen:)``.
struct UpdatesRow: View {
    /// The person's updates.
    let story: Story
    /// The ring round their face: an arc for each update, seen or not.
    let ring: AvatarRing
    /// When they last posted.
    let latest: Date
    /// The moment the page opened, which the time since they posted is counted to.
    let now: Date
    /// Opens their updates.
    let open: () -> Void

    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone
    @Environment(\.locale) private var locale

    var body: some View {
        let posted = TimestampMoment(date: latest, now: now, calendar: calendar, timeZone: timeZone, locale: locale)
        let ago = TimestampFormat.words(.relative, at: posted).text(in: locale)
        Button(action: open) {
            ListRow(Text(verbatim: story.name), subtitle: ago) {
                Avatar(story.name, colorSeed: story.id)
                    .photo(story.photo)
                    .ring(ring)
            }
        }
    }
}

/// The updates the page opened, full screen: each a person's words on a colour, which VoiceOver reads as the update,
/// with how many people viewed it under the person's own.
struct UpdatesViewer: View {
    @Binding var feed: UpdatesFeed

    var body: some View {
        StoryViewer(
            feed.viewing,
            position: Binding { feed.position ?? Story.Position(story: UpdatesFeed.ownID) } set: { feed.show($0) },
            progress: feed.progress
        ) { _, item in
            let caption = feed.captions[item.id] ?? ""
            MediaBackdrop {
                Text(verbatim: caption)
                    .textRole(.title)
                    .multilineTextAlignment(.center)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
            .accessibilityLabel(Text(verbatim: caption))
        } footer: { _ in
            UpdatesViewerFooter(viewers: feed.shownViewers)
        } onPauseChange: { isPaused in
            feed.pause(isPaused)
        } onDismiss: {
            feed.close()
        }
    }
}

/// Under the person's own update, how many people viewed it; nothing under anyone else's.
struct UpdatesViewerFooter: View {
    /// How many people viewed the update showing; nil where it isn't the person's own.
    let viewers: Int?

    /// The footer's words for `viewers`: "Viewed by 12"; nil for none.
    static func words(viewers: Int?) -> String? {
        viewers.map { "Viewed by \($0)" }
    }

    var body: some View {
        if let words = Self.words(viewers: viewers) {
            Label {
                Text(verbatim: words)
                    .textRole(.secondary)
            } icon: {
                Icon(systemImage: "eye")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

#Preview("Updates") {
    PagePreview(.updates) { (state: UpdatesState) in
        UpdatesPage(state: state)
    }
}
