import Foundation

/// Who or what a notification is about, which its row shows at its leading edge.
enum SampleNotificationSubject: Hashable {
    /// One of the sample's people, by identifier.
    case person(String)
    /// Several of them: those shown, by identifier, and how many there are in all.
    case people([String], total: Int)
    /// News of the app's own, with its symbol.
    case app(systemImage: String)
}

/// Where opening a notification takes the person using the app.
enum SampleNotificationTarget: Hashable {
    /// A person's profile, by identifier, where things stand between them.
    case profile(String, ProfileDetailState)
    /// The requests, in a state.
    case requests(RequestsState)
    /// The person's own profile, to edit.
    case ownProfile
}

/// One entry in the person's notifications: who or what it's about, its sentence in the app's words, when it
/// happened, whether it's been read, a picture of what it's about where there's one, and where it leads.
struct SampleNotification: Hashable, Identifiable {
    /// The entry's identifier.
    let id: String
    /// Who or what it's about.
    let subject: SampleNotificationSubject
    /// What happened, in the app's words.
    let sentence: String
    /// When it happened.
    let date: Date
    /// Whether the person hasn't read it yet.
    var isUnread = false
    /// A picture of what it's about; nil for none.
    var thumbnail: ImageReference?
    /// Where opening it leads.
    let target: SampleNotificationTarget
}

extension SamplePeople {
    /// The person's notifications at `now`, newest first: three from the last day, unread, one about several people,
    /// and four older ones, read, two of them the app's own news.
    static func notifications(at now: Date) -> [SampleNotification] {
        let hour: TimeInterval = 3_600
        let day = 24 * hour
        return [
            SampleNotification(id: "n1", subject: .person("u102"), sentence: "Kabir sent you interest.",
                               date: now.addingTimeInterval(-2 * hour), isUnread: true,
                               target: .profile("u102", .received)),
            SampleNotification(id: "n2", subject: .person("u103"), sentence: "Nisha accepted your interest.",
                               date: now.addingTimeInterval(-6 * hour), isUnread: true,
                               target: .profile("u103", .accepted)),
            SampleNotification(id: "n3", subject: .people(["u105", "u106"], total: 5),
                               sentence: "Tanvi, Imran and 3 others liked your photo.",
                               date: now.addingTimeInterval(-20 * hour), isUnread: true, thumbnail: ownPhoto,
                               target: .ownProfile),
            SampleNotification(id: "n4", subject: .app(systemImage: "checkmark.seal"),
                               sentence: "Your new photo was checked and now shows on your profile.",
                               date: now.addingTimeInterval(-2 * day), thumbnail: ownPhoto, target: .ownProfile),
            SampleNotification(id: "n5", subject: .person("u101"), sentence: "Meera viewed your profile.",
                               date: now.addingTimeInterval(-3 * day), target: .profile("u101", .notSent)),
            SampleNotification(id: "n6", subject: .person("u104"),
                               sentence: "Your interest to Arjun ran out. You can send it again.",
                               date: now.addingTimeInterval(-8 * day), target: .requests(.sent)),
            SampleNotification(id: "n7", subject: .app(systemImage: "lightbulb"),
                               sentence: "Profiles with three or more photos get more replies.",
                               date: now.addingTimeInterval(-9 * day), target: .ownProfile)
        ]
    }
}
