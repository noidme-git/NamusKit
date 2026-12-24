import Foundation
import NamusKitUI

/// The states a conversation's info is shown in: a person's; a group's; a person the person using the app blocked; a
/// muted group's; a failed load; and loading.
enum InfoState: PageState {
    case person
    case group
    case blocked
    case muted
    case failed
    case loading

    static let gallery = InfoState.person
}

/// One member of a group, as its info lists them.
struct GroupMember: Identifiable, Equatable {
    /// Who they are.
    let id: String
    /// Their name, or "You".
    let name: String
    /// Their own line; nil for the person using the app.
    let about: String?
    /// Whether they're one of the group's admins.
    let isAdmin: Bool
    /// Their profile photo, where they have one.
    var photo: ImageReference?
}

/// A conversation's info as its page keeps it: who it's with, their own line, their number or the group's members,
/// whether its alerts are off and the person is blocked, and whether the destructive button is asking first. A value
/// the page keeps; muting, blocking and leaving go through it, and what the page shows is worked out from it.
struct ChatInfo: Equatable {
    /// Who the conversation is with: a person, or a group.
    let subject: SampleChatSubject
    /// Whether the conversation's alerts are off.
    var isMuted: Bool
    /// Whether the person using the app blocked the person.
    private(set) var isBlocked = false
    /// Whether the person using the app left the group.
    private(set) var hasLeft = false
    /// Whether the destructive button is asking before it blocks or leaves.
    private(set) var isConfirming = false
    /// Where the load stands.
    private(set) var phase = ContentPhase.loaded
    /// Whether a call is going on, made small over the conversation the info was opened from.
    private let isInCall: Bool

    /// The info of the conversation with `subject`, muted where its conversation is, opened under a call made small
    /// where `isInCall`.
    init(subject: SampleChatSubject, isInCall: Bool = false) {
        self.subject = subject
        self.isInCall = isInCall
        // Whether a conversation is muted doesn't change with the time, so the sample's own moment finds it.
        isMuted = SampleChats.chats(at: SampleChats.moment).first { $0.id == subject.id }?.isMuted ?? false
    }

    /// The info in `state`.
    init(_ state: InfoState) {
        self.init(subject: Self.subject(for: state))
        switch state {
        case .blocked: isBlocked = true
        case .failed: phase = .failed
        case .loading: phase = .loading
        case .person, .group, .muted: break
        }
    }

    /// Who a state's info is about: the featured person, the walking group, a person who's blocked, or the family.
    private static func subject(for state: InfoState) -> SampleChatSubject {
        switch state {
        case .group: .group(SampleChats.group("g201"))
        case .blocked: .person(SampleChats.contact("c107"))
        case .muted: .group(SampleChats.group("g202"))
        case .person, .failed, .loading: .person(SampleChats.featured)
        }
    }

    /// The person's title or the group's name.
    var title: String {
        subject.title
    }

    /// The person's profile photo, where they have one; nil for a group, which shows its initials.
    var photo: ImageReference? {
        if case .person(let contact) = subject {
            return contact.photo
        }
        return nil
    }

    /// A group's kind and size; nil for a person, whose number shows instead.
    var subtitle: String? {
        subject.isGroup ? "Group · \(members.count) members" : nil
    }

    /// The person's own line, or what the group is for.
    var about: String {
        switch subject {
        case .person(let contact): contact.about
        case .group(let group): group.about
        }
    }

    /// The person's number, to copy; nil for a group.
    var identifier: String? {
        if case .person(let contact) = subject {
            return contact.phone
        }
        return nil
    }

    /// A group's members in the order they joined, its admins marked, and the person using the app last while they're
    /// in it; none for a person.
    var members: [GroupMember] {
        guard case .group(let group) = subject else { return [] }
        let others = group.members.map(SampleChats.contact).map { contact in
            GroupMember(
                id: contact.id,
                name: contact.title,
                about: contact.about,
                isAdmin: group.admins.contains(contact.id),
                photo: contact.photo
            )
        }
        return hasLeft ? others : others + [GroupMember(id: "you", name: "You", about: nil, isAdmin: false)]
    }

    /// What the destructive button says: Block or Unblock for a person, Exit Group for a group; nil once the person
    /// left the group, when the info only shows it.
    var destructiveTitle: String? {
        switch subject {
        case .person: isBlocked ? "Unblock \(title)" : "Block \(title)"
        case .group: hasLeft ? nil : "Exit Group"
        }
    }

    /// Whether the destructive button takes something away, and so asks first: Block and Exit Group; Unblock gives
    /// back.
    var asksFirst: Bool {
        !isBlocked
    }

    /// Whether the person using the app can call from the info: not a person they blocked, nor a group they left,
    /// nor anyone while a call is going on.
    var canCall: Bool {
        !isBlocked && !hasLeft && !isInCall
    }

    /// What the destructive button does: Block and Exit Group ask first; Unblock unblocks at once.
    mutating func pressDestructive() {
        if asksFirst {
            isConfirming = true
        } else {
            isBlocked = false
        }
    }

    /// Blocks the person, or leaves the group, as the question's answer does. It does so whichever way the question
    /// closed first, so a dialog that clears its question before it runs its button still blocks or leaves.
    mutating func confirm() {
        isConfirming = false
        if subject.isGroup {
            hasLeft = true
        } else {
            isBlocked = true
        }
    }

    /// Keeps things as they are, as closing the question does.
    mutating func cancelConfirming() {
        isConfirming = false
    }

    /// Loads the info again after a failure.
    mutating func reload() {
        if phase == .failed {
            phase = .loaded
        }
    }
}
