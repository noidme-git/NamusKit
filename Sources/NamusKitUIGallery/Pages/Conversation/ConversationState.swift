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
