import Foundation

/// The states a conversation is shown in: with one person, everything read; with a group; opened at the first unread
/// item; while the person types; replying; editing; recording a voice message; selecting items; in a group only its
/// admins write to; with a stranger; with nothing in it yet; offline with what it last had; a failed load; and
/// loading.
enum ConversationState: PageState {
    case oneToOne
    case group
    case unread
    case typing
    case replying
    case editing
    case recording
    case selecting
    case readOnly
    case stranger
    case empty
    case offline
    case failed
    case loading

    static let gallery = ConversationState.oneToOne
}

extension ConversationState {
    /// The conversation the state shows, at `now`: the group's, the volunteers' that only admins write to, a
    /// stranger's, the featured person's as the inbox meets it with three unread, or with everything read and the
    /// person's own three answers at its end.
    func chat(at now: Date) -> SampleChat {
        var chat = SampleChats.chat(SampleChats.featured.id, at: now)
        switch self {
        case .group: return SampleChats.chat("g201", at: now)
        case .readOnly: return SampleChats.chat("g203", at: now)
        case .stranger: return SampleChats.chat("c110", at: now)
        case .unread: return chat
        case .empty: chat.messages = []
        case .oneToOne, .typing, .replying, .editing, .recording, .selecting, .offline, .failed, .loading:
            chat.messages = SampleChats.Messages(now: now).featured(upTo: "m17")
        }
        chat.firstUnread = nil
        chat.typing = self == .typing ? SampleChats.featured.id : nil
        return chat
    }
}
