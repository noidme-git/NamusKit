import NamusKitGroups

extension Conversation.ID {
    /// The conversation of the group with `id`, which NamusKitGroups keeps: named by its identifier as 64 lowercase
    /// hexadecimal digits.
    public init(group id: GroupID) {
        self = .group(id.hexEncodedString())
    }

    /// The NamusKitGroups group this conversation belongs to; nil for a conversation with one person, and for a
    /// group named by anything but a group identifier's 64 lowercase hexadecimal digits.
    public var groupID: GroupID? {
        guard case .group(let text) = self, let id = try? GroupID(hexEncoded: text), id.hexEncodedString() == text
        else { return nil }
        return id
    }
}
