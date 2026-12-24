import NamusKitCore
import NamusKitUI

/// How an inbox shows a group: its name as its members set it, its picture, and who is in it.
///
/// An ``InboxDirectory`` gives one for each group's conversation. A group without a name is titled by its members'
/// names, the first four of them and how many more, such as "Ana, Ben, Cleo, Dev and 2 others".
///
/// ```swift
/// let climbing = InboxGroup(name: "Climbing", members: [ana, ben])
/// ```
public struct InboxGroup: Sendable, Hashable {
    /// The group's name; nil, or only white space, to title it by its members.
    public var name: String?
    /// The group's picture; nil to show initials.
    public var image: ImageReference?
    /// The group's other members, the person using the app left out, in the order its title names them.
    public var members: [PersonID]

    /// Creates how a group shows.
    ///
    /// - Parameters:
    ///   - name: The group's name; none by default.
    ///   - image: The group's picture; none by default.
    ///   - members: The group's other members, in the order its title names them; none by default.
    public init(name: String? = nil, image: ImageReference? = nil, members: [PersonID] = []) {
        self.name = name
        self.image = image
        self.members = members
    }
}
