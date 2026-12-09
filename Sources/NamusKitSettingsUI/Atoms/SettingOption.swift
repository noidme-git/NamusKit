import Foundation

/// One of the options a choice setting offers, such as "Dark" for an appearance.
///
/// Its ``id`` is what the setting stores and exports, so it never changes once the app ships; its ``title`` is what
/// the person reads, and can. The settings model writes an option's ID to its log only redacted, so an ID may be
/// built from what identifies an account or a person.
public struct SettingOption: Identifiable, Sendable {
    /// What the setting stores when this option is chosen, such as `"dark"`.
    public var id: String
    /// What the person reads.
    public var title: LocalizedStringResource
    /// An SF Symbol shown beside the title; none by default.
    public var systemImage: String?

    /// Creates an option.
    ///
    /// - Parameters:
    ///   - id: What the setting stores when this option is chosen. Never change it once the app ships.
    ///   - title: What the person reads.
    ///   - systemImage: An SF Symbol shown beside the title; none by default.
    public init(_ id: String, title: LocalizedStringResource, systemImage: String? = nil) {
        self.id = id
        self.title = title
        self.systemImage = systemImage
    }
}
