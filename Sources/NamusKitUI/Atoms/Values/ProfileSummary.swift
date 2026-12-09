import SwiftUI

/// What a profile card shows about a person: in a stack of cards, a grid of tiles, or a row of requests.
///
/// The app decides what the person viewing may see. A photo they may not see yet is concealed: the kit shows a
/// placeholder, or the blurred preview the app made, and never the photo, which must not reach the phone until it's
/// allowed. Concealed facts work the same way: a ``Fact`` the person may not see holds no value (see
/// ``Fact/Value/concealed``).
///
/// ```swift
/// ProfileSummary(
///     id: profile.id,
///     name: profile.firstName,
///     age: 29,
///     headline: Text(verbatim: profile.headline),
///     photos: [
///         .visible(id: "first", image: ImageReference(id: profile.photoID)),
///         .concealed(id: "second", preview: nil)
///     ],
///     verifications: [.photo],
///     highlights: [Highlight(Text("Profile created by her father"), systemImage: "person.2")],
///     distance: Measurement(value: 3, unit: .kilometers),
///     presence: .recentlyActive
/// )
/// ```
public struct ProfileSummary: Sendable, Equatable, Identifiable {
    /// One of a profile's photos, as the person viewing may see it.
    ///
    /// A photo keeps its identifier whether it's visible or concealed, so a gallery keys it the same way once the
    /// person is allowed to see it, and two concealed photos are still two photos.
    public enum Photo: Sendable, Hashable, Identifiable {
        /// A photo the person may see.
        case visible(id: String, image: ImageReference)
        /// A photo the person may not see yet, with a blurred preview the app made, or nil for a placeholder.
        case concealed(id: String, preview: ImageReference?)

        /// The photo's identifier, unique among the profile's photos. The kit's logs write it only redacted.
        public var id: String {
            switch self {
            case .visible(let id, _), .concealed(let id, _): id
            }
        }
    }

    /// The profile's identifier. The kit's logs write it only redacted.
    public var id: String
    /// The name to show, as it is. A `String`, not a `Text`, since the kit makes initials from it where there's no
    /// photo.
    public var name: String
    /// The person's age in years, worked out by the app; nil to show none.
    public var age: Int?
    /// A line about the person, such as their work or a prompt's answer; nil for none.
    public var headline: Text?
    /// The person's photos, in order, each visible or concealed.
    public var photos: [Photo]
    /// What has been checked about the person, in the order the badges show.
    public var verifications: [VerificationKind]
    /// Short words about the person, such as interests or a diet, in order.
    public var tags: [Text]
    /// Labelled details, such as height or education, in order.
    public var facts: [Fact]
    /// Short highlights about the profile, such as who manages it, "Liked you" or "New here", in order.
    public var highlights: [Highlight]
    /// How far away the person is; nil to show no distance. The app passes no more than the person viewing may know:
    /// the kit's views show it in whole units with a floor, but an exact distance on the phone can still be worked
    /// back to a place.
    public var distance: Measurement<UnitLength>?
    /// Whether the person is around, in the words a conversation uses too.
    public var presence: Presence

    /// Creates a profile summary.
    ///
    /// - Parameters:
    ///   - id: The profile's identifier.
    ///   - name: The name to show, as it is.
    ///   - age: The person's age in years; none by default.
    ///   - headline: A line about the person; none by default.
    ///   - photos: The person's photos, each visible or concealed; none by default.
    ///   - verifications: What has been checked about the person; none by default.
    ///   - tags: Short words about the person; none by default.
    ///   - facts: Labelled details; none by default.
    ///   - highlights: Short highlights about the profile; none by default.
    ///   - distance: How far away the person is; none by default.
    ///   - presence: Whether the person is around; nothing shown by default.
    public init(
        id: String,
        name: String,
        age: Int? = nil,
        headline: Text? = nil,
        photos: [Photo] = [],
        verifications: [VerificationKind] = [],
        tags: [Text] = [],
        facts: [Fact] = [],
        highlights: [Highlight] = [],
        distance: Measurement<UnitLength>? = nil,
        presence: Presence = .hidden
    ) {
        self.id = id
        self.name = name
        self.age = age
        self.headline = headline
        self.photos = photos
        self.verifications = verifications
        self.tags = tags
        self.facts = facts
        self.highlights = highlights
        self.distance = distance
        self.presence = presence
    }
}
