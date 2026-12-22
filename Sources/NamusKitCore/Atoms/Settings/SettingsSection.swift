import Foundation

/// A group of settings under one title, contributed by a kit or by the app.
///
/// Sections are ordered by ``order``, lowest first; sections with the same order keep the order they were added in.
/// Leave gaps between the orders you pick (100, 200, 300) so a contributor can place a section between two others.
///
/// ```swift
/// let privacy = SettingsSection(
///     "privacy",
///     title: "Privacy",
///     footer: "Turn off read receipts and you won't see other people's either.",
///     systemImage: "lock.fill",
///     order: 200,
///     settings: [
///         .toggle("privacy.read-receipts", title: "Read receipts", default: true),
///         .toggle("privacy.typing", title: "Typing indicator", default: false)
///     ]
/// )
/// ```
///
/// A section is `Identifiable` and `Sendable`, so a kit can add it to the app's ``Registry`` at start-up, and the app
/// reads every kit's sections back into NamusKitSettingsUI's `SettingsRegistry`. The kit follows the person's values
/// through a ``SettingsReader``.
public struct SettingsSection: Identifiable, Sendable {
    /// Identifies the section among all the app's sections, such as `"privacy"`. A section added with the ID of one
    /// already there replaces it.
    public var id: String
    /// The section's heading.
    public var title: LocalizedStringResource
    /// Words under the section, explaining its settings; none by default.
    public var footer: LocalizedStringResource?
    /// An SF Symbol for the section, where a screen lists sections as pages; none by default.
    public var systemImage: String?
    /// Where the section goes among the others: lowest first.
    public var order: Int
    /// Other words a person might search for to find the whole section; its title is always searched.
    public var keywords: [LocalizedStringResource]
    /// The section's settings, in the order shown.
    public var settings: [Setting]

    /// Creates a section.
    ///
    /// - Parameters:
    ///   - id: Identifies the section among all the app's sections.
    ///   - title: The section's heading.
    ///   - footer: Words under the section; none by default.
    ///   - systemImage: An SF Symbol for the section; none by default.
    ///   - order: Where the section goes among the others, lowest first; 0 by default.
    ///   - keywords: Other words a person might search for to find the whole section.
    ///   - settings: The section's settings, in the order shown.
    public init(
        _ id: String,
        title: LocalizedStringResource,
        footer: LocalizedStringResource? = nil,
        systemImage: String? = nil,
        order: Int = 0,
        keywords: [LocalizedStringResource] = [],
        settings: [Setting]
    ) {
        self.id = id
        self.title = title
        self.footer = footer
        self.systemImage = systemImage
        self.order = order
        self.keywords = keywords
        self.settings = settings
    }
}
