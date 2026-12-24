import Foundation

/// One person's run of updates, as a ``StoryViewer`` shows them: who posted them, and each item in the order it
/// plays, such as a photo, a video or words on a colour, with how long it shows.
///
/// The app passes in the items as it has them, and draws each one itself; the kit keeps only what it needs to move
/// between them and to say when each was posted. The kit's logs never write a name, an identifier or a date.
///
/// ```swift
/// Story(
///     id: contact.id,
///     name: contact.name,
///     photo: contact.photo,
///     items: contact.updates.map { Story.Item(id: $0.id, date: $0.postedAt, duration: $0.videoLength ?? .seconds(5)) }
/// )
/// ```
public struct Story: Sendable, Equatable, Identifiable {
    /// One item of a story: its identity, when it was posted, and how long it shows.
    public struct Item: Sendable, Equatable, Identifiable {
        /// The item's identity, which the app draws it by.
        public var id: String
        /// When it was posted.
        public var date: Date
        /// How long it shows before the viewer moves on by itself, such as a video's length. One of no length stays
        /// until a person moves on.
        public var duration: Duration

        /// Creates an item of a story.
        ///
        /// - Parameters:
        ///   - id: The item's identity.
        ///   - date: When it was posted.
        ///   - duration: How long it shows before the viewer moves on by itself: 5 seconds by default, time to look
        ///     at a photo or read a few words on a colour. Give a video its length.
        public init(id: String, date: Date, duration: Duration = .seconds(5)) {
            self.id = id
            self.date = date
            self.duration = duration
        }
    }

    /// Where a person is among the stories: which story, and which of its items, from 0.
    ///
    /// The viewer moves it for a person's taps, swipes and VoiceOver's actions, and as an item plays to its end, with
    /// ``next(in:)``, the step it takes for a tap, so both move alike; the app may move it too, such as to open on a
    /// person's first item not seen. Every step starts from the item the viewer shows for a position: its story's,
    /// kept within the story's items, or, for a story the stories don't hold or one without items, the first item of
    /// the first story that has any.
    public struct Position: Sendable, Hashable {
        /// The story's identity.
        public var story: Story.ID
        /// The item's index in the story, from 0.
        public var item: Int

        /// Creates a position.
        ///
        /// - Parameters:
        ///   - story: The story's identity.
        ///   - item: The item's index in the story, from 0; the first by default.
        public init(story: Story.ID, item: Int = 0) {
            self.story = story
            self.item = item
        }

        /// The item after the one this position shows among `stories`: the story's next, else the first of the next
        /// story that has items; nil after the last, or where no story has items. Where it's nil, the viewer closes, as
        /// a tap past the last item or the last item playing out closes it.
        public func next(in stories: [Story]) -> Position? {
            guard let found = resolved(in: stories) else { return nil }
            let (index, current) = found
            if current.item + 1 < stories[index].items.count {
                return Position(story: current.story, item: current.item + 1)
            }
            return stories[(index + 1)...].first { !$0.items.isEmpty }.map { Position(story: $0.id) }
        }

        /// The item before the one this position shows among `stories`: the story's item before, else the last of the
        /// story before that has items; nil before the first, or where no story has items.
        public func previous(in stories: [Story]) -> Position? {
            guard let found = resolved(in: stories) else { return nil }
            let (index, current) = found
            if current.item > 0 {
                return Position(story: current.story, item: current.item - 1)
            }
            return stories[..<index].last { !$0.items.isEmpty }.map { Position(story: $0.id, item: $0.items.count - 1) }
        }

        /// The item this position shows among `stories`, and its story's index among them: its story's, kept within
        /// the story's items; for a story `stories` doesn't hold, or one without items, the first item of the first
        /// story that has any; nil where none has. The one rule for the viewer's drawing and every step, the app's and
        /// a person's, so they all start from the item a person sees.
        func resolved(in stories: [Story]) -> (index: Int, position: Position)? {
            if let index = stories.firstIndex(where: { $0.id == story }), !stories[index].items.isEmpty {
                return (index, Position(story: story, item: min(max(item, 0), stories[index].items.count - 1)))
            }
            guard let index = stories.firstIndex(where: { !$0.items.isEmpty }) else { return nil }
            return (index, Position(story: stories[index].id))
        }
    }

    /// The story's identity, such as its poster's. The kit's logs never write it.
    public var id: String
    /// Who posted it, shown as it is: over the items, and as the initials on their face until the photo loads.
    public var name: String
    /// Their photo, loaded through the app's ``ImageLoader``; none for the initials alone.
    public var photo: ImageReference?
    /// The items, in the order they play.
    public var items: [Item]

    /// Creates a story.
    ///
    /// - Parameters:
    ///   - id: The story's identity.
    ///   - name: Who posted it, shown as it is.
    ///   - photo: Their photo; none by default.
    ///   - items: The items, in the order they play.
    public init(id: String, name: String, photo: ImageReference? = nil, items: [Item]) {
        self.id = id
        self.name = name
        self.photo = photo
        self.items = items
    }
}
