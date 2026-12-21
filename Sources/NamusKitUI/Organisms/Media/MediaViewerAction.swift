import SwiftUI

/// Something a person can do with the item a ``MediaViewer`` shows: the app's own, such as Share, Forward or Delete,
/// shown as an icon button in the viewer's bottom bar.
///
/// The app gives the words, the symbol and what it does; the kind tells the viewer whether the action takes the item
/// out of the app, which a protected or a view-once item never offers, and is all the log writes of a tap.
///
/// ```swift
/// MediaViewerAction("Forward", kind: .forward, systemImage: "arrowshape.turn.up.forward") { index in
///     forwarding = media[index]
/// }
/// ```
public struct MediaViewerAction {
    /// What an action does with an item, as the viewer's rules and its log know it.
    public enum Kind: Sendable, Hashable, CaseIterable {
        /// Hands it to another app, as the system's share sheet does: takes it out of the app.
        case share
        /// Saves it to the device: takes it out of the app.
        case save
        /// Sends it on to another conversation: takes it out of its own.
        case forward
        /// Answers it.
        case reply
        /// Deletes it.
        case delete
        /// Anything else the app does with it, inside the app.
        case other

        /// Whether it takes the item out of the app, or out of its conversation.
        var takesItemOut: Bool {
            switch self {
            case .share, .save, .forward: true
            case .reply, .delete, .other: false
            }
        }
    }

    let title: Text
    let kind: Kind
    let systemImage: String
    let role: ButtonRole?
    let perform: (Int) -> Void

    /// Creates an action titled by a localized string from the app's main bundle.
    ///
    /// - Parameters:
    ///   - titleKey: What the action does, such as "Forward": its button's name for VoiceOver and Voice Control.
    ///   - kind: What it does with the item, for the viewer's rules and its log.
    ///   - systemImage: The SF Symbol its button shows.
    ///   - role: Its role, such as destructive for Delete; none by default.
    ///   - action: What it does with the item at an index among the viewer's items.
    public init(
        _ titleKey: LocalizedStringKey,
        kind: Kind,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping (_ index: Int) -> Void
    ) {
        self.init(Text(titleKey), kind: kind, systemImage: systemImage, role: role, action: action)
    }

    /// Creates an action titled by a localized string resource, such as one from a package's own bundle.
    @_disfavoredOverload
    public init(
        _ titleResource: LocalizedStringResource,
        kind: Kind,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping (_ index: Int) -> Void
    ) {
        self.init(Text(titleResource), kind: kind, systemImage: systemImage, role: role, action: action)
    }

    /// Creates an action titled by a `Text` you have formatted.
    ///
    /// - Parameters:
    ///   - title: What the action does: its button's name for VoiceOver and Voice Control.
    ///   - kind: What it does with the item, for the viewer's rules and its log.
    ///   - systemImage: The SF Symbol its button shows.
    ///   - role: Its role, such as destructive for Delete; none by default.
    ///   - action: What it does with the item at an index among the viewer's items.
    public init(
        _ title: Text,
        kind: Kind,
        systemImage: String,
        role: ButtonRole? = nil,
        action: @escaping (_ index: Int) -> Void
    ) {
        self.title = title
        self.kind = kind
        self.systemImage = systemImage
        self.role = role
        perform = action
    }
}
