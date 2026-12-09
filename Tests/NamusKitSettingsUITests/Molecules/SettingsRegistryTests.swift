import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSettingsUI

struct SettingsRegistryTests {
    let world = World()

    // MARK: Order

    @Test("Sections go lowest order first, whatever order they're added in")
    func order() {
        let registry = world.registry()
        #expect(registry.sections.map(\.id) == ["appearance", "profile", "privacy", "notifications", "safety", "about"])
    }

    @Test("Sections with the same order keep the order they were added in")
    func stableOrder() {
        let registry = world.registry([
            SettingsSection("c", title: "C", order: 1, settings: []),
            SettingsSection("a", title: "A", order: 1, settings: []),
            SettingsSection("first", title: "First", order: 0, settings: []),
            SettingsSection("b", title: "B", order: 1, settings: [])
        ])
        #expect(registry.sections.map(\.id) == ["first", "c", "a", "b"])
    }

    @Test("Settings keep the order their section gives them")
    func settingOrder() {
        let registry = world.registry()
        let notifications = registry.sections.first { $0.id == "notifications" }
        #expect(notifications?.settings.map(\.key) == [Keys.notificationsOn, Keys.preview, Keys.previewLines])
    }

    @Test("A section added with an ID that's there replaces it in its place, with its new order")
    func replacing() {
        var registry = world.registry([
            SettingsSection("a", title: "A", order: 1, settings: [.toggle("a.one", title: "One", default: true)]),
            SettingsSection("b", title: "B", order: 1, settings: []),
            SettingsSection("c", title: "C", order: 1, settings: [])
        ])
        registry.add(SettingsSection("a", title: "A2", order: 1, settings: [
            .toggle("a.two", title: "Two", default: true)
        ]))
        #expect(registry.sections.map(\.id) == ["a", "b", "c"])
        #expect(registry.sections.first?.settings.map(\.key) == ["a.two"])
        #expect(registry.setting(for: "a.one") == nil)
        #expect(registry.setting(for: "a.two") != nil)

        registry.add(SettingsSection("a", title: "A3", order: 2, settings: [
            .toggle("a.one", title: "One", default: true)
        ]))
        #expect(registry.sections.map(\.id) == ["b", "c", "a"])
        #expect(registry.setting(for: "a.one") != nil)
        #expect(registry.setting(for: "a.two") == nil)
    }

    @Test("Sections read back from NamusKitCore's registry keep their order and replacements")
    func fromCoreRegistry() {
        var contributions = Registry()
        contributions.add(Sample.privacy)
        contributions.add(Sample.appearance)
        contributions.add(SettingsSection("privacy", title: "Privacy", order: 200, settings: [
            .toggle(Keys.typing, title: "Typing indicator", default: true)
        ]))
        let registry = SettingsRegistry(sections: contributions.entries(of: SettingsSection.self))
        #expect(registry.sections.map(\.id) == ["appearance", "privacy"])
        #expect(registry.setting(for: Keys.readReceipts) == nil)
        #expect(registry.setting(for: Keys.typing)?.defaultValue == true)
    }

    // MARK: Keys

    @Test("Every setting can be found by its key")
    func lookUp() {
        let registry = world.registry()
        for key in [Keys.theme, Keys.status, Keys.safetyContact, Keys.clearCache, Keys.help, Keys.version] {
            #expect(registry.setting(for: key)?.key == key)
        }
        #expect(registry.setting(for: "nobody.has-this") == nil)
        #expect(registry.allSettings.count == 13)
    }

    @Test("A key that's taken, in another section or the same one, leaves the later setting out")
    func duplicateKeys() {
        let registry = world.registry([
            SettingsSection("a", title: "A", order: 1, settings: [
                .toggle("shared", title: "First", default: true),
                .toggle("shared", title: "Again", default: false)
            ]),
            SettingsSection("b", title: "B", order: 2, settings: [
                .number("shared", title: "Later", in: 0...1, default: 0),
                .toggle("b.own", title: "Own", default: true)
            ])
        ])
        #expect(registry.setting(for: "shared")?.defaultValue == true)
        #expect(registry.sections.map { $0.settings.map(\.key) } == [["shared"], ["b.own"]])
    }

    @Test("A setting made wrongly is left out, and the rest of its section kept")
    func wronglyMade() {
        let registry = world.registry([
            SettingsSection("a", title: "A", settings: [
                .toggle("", title: "No key", default: true),
                .number("a.bad", title: "Bad", in: 0...1, default: 5),
                .toggle("a.good", title: "Good", default: true)
            ])
        ])
        #expect(registry.sections.first?.settings.map(\.key) == ["a.good"])
        #expect(registry.setting(for: "a.bad") == nil)
    }

    @Test("A section keeps its title, footer, symbol and keywords")
    func sectionValues() {
        let registry = world.registry()
        let privacy = registry.sections.first { $0.id == "privacy" }
        #expect(privacy?.footer != nil)
        #expect(privacy?.order == 200)
        let appearance = registry.sections.first { $0.id == "appearance" }
        #expect(appearance?.keywords.count == 1)
        #expect(appearance?.footer == nil)
    }

    // MARK: Dependencies

    @Test("A setting without a condition is always shown")
    func unconditional() throws {
        let registry = world.registry()
        let setting = try #require(registry.setting(for: Keys.notificationsOn))
        #expect(registry.isShown(setting) { _ in nil })
    }

    @Test("A setting is shown while the one it depends on holds what it asks")
    func dependency() throws {
        let registry = world.registry()
        let preview = try #require(registry.setting(for: Keys.preview))
        #expect(registry.isShown(preview) { $0 == Keys.notificationsOn ? true : nil })
        #expect(!registry.isShown(preview) { $0 == Keys.notificationsOn ? false : nil })
        #expect(!registry.isShown(preview) { _ in nil })
    }

    @Test("Hiding a setting hides what depends on it, down the chain")
    func chain() throws {
        let registry = world.registry()
        let lines = try #require(registry.setting(for: Keys.previewLines))
        let allOn: [SettingKey: SettingValue] = [Keys.notificationsOn: true, Keys.preview: true]
        #expect(registry.isShown(lines) { allOn[$0] })
        let parentOff: [SettingKey: SettingValue] = [Keys.notificationsOn: false, Keys.preview: true]
        #expect(!registry.isShown(lines) { parentOff[$0] })
        let middleOff: [SettingKey: SettingValue] = [Keys.notificationsOn: true, Keys.preview: false]
        #expect(!registry.isShown(lines) { middleOff[$0] })
    }

    @Test("A condition on a choice holds for the option it names")
    func choiceCondition() throws {
        let registry = world.registry([Sample.appearance, SettingsSection("x", title: "X", settings: [
            .toggle("x.contrast", title: "Contrast", default: false, shownWhen: .differs(Keys.theme, "system"))
        ])])
        let contrast = try #require(registry.setting(for: "x.contrast"))
        #expect(!registry.isShown(contrast) { $0 == Keys.theme ? "system" : nil })
        #expect(registry.isShown(contrast) { $0 == Keys.theme ? "dark" : nil })
    }

    @Test("A condition on a missing key, a setting without a value, or a circle never holds, and says why")
    func neverShown() throws {
        let registry = world.registry([SettingsSection("x", title: "X", settings: [
            .toggle("x.orphan", title: "Orphan", default: true, shownWhen: .isOn("nobody.has-this")),
            .info("x.info", title: "Info", value: "1"),
            .toggle("x.on-info", title: "On info", default: true, shownWhen: .equals("x.info", "1")),
            .toggle("x.a", title: "A", default: true, shownWhen: .isOn("x.b")),
            .toggle("x.b", title: "B", default: true, shownWhen: .isOn("x.a")),
            .toggle("x.c", title: "C", default: true, shownWhen: .isOn("x.a")),
            .toggle("x.fine", title: "Fine", default: true, shownWhen: .isOn("x.top")),
            .toggle("x.top", title: "Top", default: true)
        ])])
        for key: SettingKey in ["x.orphan", "x.on-info", "x.a", "x.b", "x.c"] {
            let setting = try #require(registry.setting(for: key))
            #expect(!registry.isShown(setting) { _ in true }, "\(key)")
        }
        let problems = Dictionary(uniqueKeysWithValues: registry.conditionProblems.map { ($0.key, $0.problem) })
        #expect(Set(problems.keys) == ["x.orphan", "x.on-info", "x.a", "x.b", "x.c"])
        #expect(problems["x.orphan"] == "it depends on a key no section has")
        #expect(problems["x.on-info"] == "it depends on a setting that holds no value")
        #expect(problems["x.c"] == "its chain of conditions goes round in a circle")
    }

    @Test("A condition that asks for a value its setting can't hold is found, and says why")
    func impossibleValue() {
        let registry = world.registry([SettingsSection("x", title: "X", settings: [
            .choice("x.mode", title: "Mode", options: [
                SettingOption("auto", title: "Auto"), SettingOption("custom", title: "Custom")
            ], default: "auto"),
            .toggle("x.on", title: "On", default: true),
            .number("x.level", title: "Level", in: 0...10, step: 1, default: 5),
            .toggle("x.typo", title: "Typo", default: true, shownWhen: .equals("x.mode", "custon")),
            .toggle("x.kind", title: "Kind", default: true, shownWhen: .isOn("x.mode")),
            .toggle("x.out", title: "Out", default: true, shownWhen: .differs("x.level", 11)),
            .toggle("x.custom", title: "Custom", default: true, shownWhen: .equals("x.mode", "custom")),
            .toggle("x.off", title: "Off", default: true, shownWhen: .isOff("x.on")),
            .toggle("x.high", title: "High", default: true, shownWhen: .differs("x.level", 10))
        ])])
        let problems = Dictionary(uniqueKeysWithValues: registry.conditionProblems.map { ($0.key, $0.problem) })
        #expect(Set(problems.keys) == ["x.typo", "x.kind", "x.out"])
        #expect(problems["x.typo"] == "it asks for a value its setting can't hold")
        #expect(problems["x.kind"] == "it asks for a value its setting can't hold")
        #expect(problems["x.out"] == "it asks for a value its setting can't hold")
    }

    @Test("A condition may name a setting in a section added later")
    func laterSection() throws {
        let registry = world.registry([
            SettingsSection("a", title: "A", settings: [
                .toggle("a.child", title: "Child", default: true, shownWhen: .isOn("b.parent"))
            ]),
            SettingsSection("b", title: "B", settings: [.toggle("b.parent", title: "Parent", default: true)])
        ])
        let child = try #require(registry.setting(for: "a.child"))
        #expect(registry.isShown(child) { $0 == "b.parent" ? true : nil })
        #expect(registry.conditionProblems.isEmpty)
    }
}
