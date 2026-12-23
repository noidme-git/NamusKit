/// How a ``Messenger`` files what a person sends: in one conversation with them, or in a thread for each subject.
///
/// An app that talks about many things with one person, such as the items a buyer asks a seller about, files by
/// subject, and starts a thread with ``Messenger/conversation(with:about:)``. Its messages, edits, deletions and
/// reactions in a thread name the ``Conversation/Subject``, which a messenger filing per person ignores, keeping
/// everything from a person together.
public enum ConversationFiling: Sendable, Hashable {
    /// One conversation per person, whatever a message is about: the default.
    case perPerson
    /// A thread per person and subject, and one conversation with each person for what's about nothing in particular.
    ///
    /// What an earlier version of this kit sends names no subject: a change goes where the message it changes is,
    /// and a reply where the message it answers is, among the sender's conversations alone; anything else goes in
    /// the conversation with them.
    case perSubject
}
