import Foundation
import NamusKitNostr
import NamusKitPlaces
import NamusKitPlacesNostr

/// A toy feed's body: a notice left for an area, with a mood the codec writes as a tag of its own.
struct Notice: Sendable, Hashable {
    var text: String
    var mood: String?
}

/// A toy feed's codec: a notice's text as the content and its mood as a `mood` tag, in a kind for each persistence.
/// Its kinds and tags can be changed, to make it break the mapping's rules.
struct NoticeCodec: AreaEventCodec {
    /// The kind of a stored notice.
    static let stored: Event.Kind = .textNote
    /// The kind of an ephemeral notice.
    static let ephemeral: Event.Kind = 20_000
    /// The kind of a replaceable notice.
    static let replaceable: Event.Kind = 30_000

    var kinds: Set<Event.Kind> = [Self.stored, Self.ephemeral, Self.replaceable]
    /// The kind it gives for each persistence, unless it's left out, when the codec keeps no posts that way.
    var kindsByPersistence: [String: Event.Kind] = [
        "ephemeral": Self.ephemeral, "stored": Self.stored, "replaceable": Self.replaceable
    ]
    /// Tags it adds to every event, such as one only the mapping may write.
    var extraTags: [Event.Tag] = []

    func kind(for persistence: AreaPost<Notice>.Persistence) throws(AreaPostError) -> Event.Kind {
        let name = switch persistence {
        case .ephemeral: "ephemeral"
        case .stored: "stored"
        case .replaceable: "replaceable"
        }
        guard let kind = kindsByPersistence[name] else { throw .unsupported }
        return kind
    }

    func encode(_ notice: Notice) throws(AreaPostError) -> (content: String, tags: [Event.Tag]) {
        guard !notice.text.isEmpty else { throw .invalid(field: "content") }
        return (notice.text, (notice.mood.map { [Event.Tag("mood", [$0])] } ?? []) + extraTags)
    }

    func decode(_ event: Event) -> Notice? {
        guard !event.content.isEmpty else { return nil }
        return Notice(text: event.content, mood: event.tags(named: "mood").first?.value)
    }
}
