import Foundation
import NamusKitCore
import Testing

/// A kit below the screens declares its settings with NamusKitCore alone and adds them to the app's registry, where
/// the app reads them back for its settings screen.
struct SettingsContributionTests {
    /// What a notifications kit contributes: a switch, a choice shown only while the switch is on, and a number.
    static let notifications = SettingsSection(
        "notifications",
        title: "Notifications",
        order: 300,
        settings: [
            .toggle("notifications.on", title: "Show notifications", default: true),
            .choice("notifications.sound", title: "Sound", options: [
                SettingOption("chime", title: "Chime"),
                SettingOption("none", title: "None")
            ], default: "chime", shownWhen: .isOn("notifications.on")),
            .number("notifications.preview-lines", title: "Preview lines", in: 1...5, step: 1, default: 2)
        ]
    )

    /// What a safety kit contributes: a private setting, which is never exported.
    static let safety = SettingsSection("safety", title: "Safety", order: 400, settings: [
        .text("safety.contact", title: "Emergency contact", default: "", isPrivate: true)
    ])

    @Test("A kit adds its section to the registry, and the app reads it back as the kit declared it")
    func contributes() throws {
        var registry = Registry()
        registry.add(Self.notifications)
        let section = try #require(registry.entries(of: SettingsSection.self).first)
        #expect(section.id == "notifications")
        #expect(section.order == 300)
        let keys: [SettingKey] = ["notifications.on", "notifications.sound", "notifications.preview-lines"]
        #expect(section.settings.map(\.key) == keys)
        #expect(section.settings.map(\.defaultValue) == [true, "chime", 2])
        #expect(section.settings.map(\.shownWhen) == [nil, .isOn("notifications.on"), nil])
    }

    @Test("Every kit's sections come back in the order the kits added them")
    func severalKits() {
        var registry = Registry()
        registry.add(Self.safety)
        registry.add(Self.notifications)
        let sections = registry.entries(of: SettingsSection.self)
        #expect(sections.map(\.id) == ["safety", "notifications"])
        #expect(sections.first?.settings.first?.isPrivate == true)
    }
}
