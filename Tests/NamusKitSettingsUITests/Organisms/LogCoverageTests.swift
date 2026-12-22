import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSettingsUI

/// Every operation of this kit that reads or writes the store, changes what's shown, decides, or fails writes to the
/// log it's given: at the level docs/KITS.md sets, under the kit's categories, and never with text a person typed, a
/// title, a search or a private value.
///
/// The tests type "Zebra" into text settings, search for "zebra", and check that no entry holds that word; they turn
/// a private switch on and check its entry says nothing of its state. They drive the model over an in-memory store,
/// so they sit with the organisms.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct LogCoverageTests {
    let world = World()

    /// Expects an entry at `level` under `category` whose message holds `fragment`.
    func expectEntry(
        _ level: LogLevel,
        _ category: String,
        _ fragment: String,
        sourceLocation: SourceLocation = #_sourceLocation
    ) {
        let found = world.sink.entries.contains { entry in
            entry.level == level && entry.category == category && entry.message.contains(fragment)
        }
        #expect(
            found,
            "No \(String(describing: level)) entry under \(category) says \"\(fragment)\"",
            sourceLocation: sourceLocation
        )
    }

    /// Expects that no entry holds a typed text, a title or a search.
    func expectNothingPersonal(sourceLocation: SourceLocation = #_sourceLocation) {
        let titles = ["Read receipts", "Emergency contact", "Automatic", "Dark mode", "Show previews", "Available"]
        for entry in world.sink.entries {
            #expect(
                entry.message.localizedCaseInsensitiveContains("zebra") == false,
                "\(entry.category): \(entry.message)",
                sourceLocation: sourceLocation
            )
            for title in titles {
                #expect(
                    entry.message.localizedCaseInsensitiveContains(title) == false,
                    "\(entry.category): \(entry.message)",
                    sourceLocation: sourceLocation
                )
            }
        }
    }

    /// Expects that no entry writes an option's ID as it is.
    func expectNoOptionIDs(sourceLocation: SourceLocation = #_sourceLocation) {
        for entry in world.sink.entries {
            #expect(
                entry.message.contains(/option (system|light|dark)\b/) == false,
                "\(entry.category): \(entry.message)",
                sourceLocation: sourceLocation
            )
        }
    }

    /// The entries about `key`.
    func entries(about key: SettingKey) -> [LogEntry] {
        world.sink.entries.filter { $0.message.contains(key.rawValue) }
    }

    // MARK: The registry

    @Test("The registry logs adding, replacing and leaving out sections and settings")
    func registry() {
        var registry = world.registry([
            SettingsSection("first", title: "Zebra", settings: [
                .toggle("a.on", title: "Zebra on", default: true),
                .toggle("a.on", title: "Zebra again", default: true),
                .number("a.bad", title: "Zebra number", in: 0...1, default: 5)
            ])
        ])
        registry.add(SettingsSection("first", title: "Zebra", settings: []))
        expectEntry(.debug, "settings-ui.registry", "Added section first with 1 settings")
        expectEntry(.warning, "settings-ui.registry", "Left out a.on from section first: its key is taken")
        expectEntry(.warning, "settings-ui.registry", "Left out a.bad from section first: its default isn't")
        expectEntry(.debug, "settings-ui.registry", "Replaced section first, now with 0 settings")
        expectNothingPersonal()
    }

    @Test("The model logs folding the words for search once, and how much each search shows, never the search")
    func search() {
        let model = world.model()
        model.searchText = "zebra receipts"
        model.searchText = "receipts"
        expectEntry(.debug, "settings-ui", "Folded the words of 6 sections for search")
        expectEntry(.debug, "settings-ui", "Search shows 0 settings in 0 sections")
        expectEntry(.debug, "settings-ui", "Search shows 1 settings in 1 sections")
        #expect(world.sink.entries.filter { $0.message.contains("Folded the words") }.count == 1)
        expectNothingPersonal()
    }

    // MARK: Loading

    @Test("The model logs loading, values it can't use, and conditions that never hold")
    func loading() throws {
        world.store.save(Data("zebra".utf8), to: "settings." + Keys.typing.rawValue)
        try world.storeValue("zebra", for: Keys.theme)
        try world.storeValue("Zebra", for: Keys.status)
        let model = world.model(Sample.sections() + [SettingsSection("x", title: "X", settings: [
            .toggle("x.orphan", title: "Orphan", default: true, shownWhen: .isOn("nobody.has-this"))
        ])])
        expectEntry(.info, "settings-ui", "Loaded 11 settings in 7 sections, 1 of them set by the person")
        expectEntry(.warning, "settings-ui", "The stored value of privacy.typing can't be read; using its default")
        expectEntry(.warning, "settings-ui", "The stored value of appearance.theme doesn't fit it")
        expectEntry(
            .warning, "settings-ui", "The condition of x.orphan doesn't work: it depends on a key no section has"
        )

        try world.storeValue("dark", for: Keys.theme)
        model.load()
        expectEntry(.info, "settings-ui", "Read 11 settings again, 2 set by the person; 1 changed")
        expectEntry(.notice, "settings-ui", "Set appearance.theme to option <id:")
        expectEntry(.notice, "settings-ui", "> by reading the store")
        expectNoOptionIDs()
        expectNothingPersonal()
    }

    // MARK: Changes

    @Test("Every change is a notice with its key, and its value only when it's safe and not private")
    func changes() throws {
        let model = world.model()
        try model.set(false, for: Keys.readReceipts)
        try model.set(1.5, for: Keys.textSize)
        try model.set("dark", for: Keys.theme)
        try model.set("Zebra", for: Keys.status)
        try model.set("Zebra Mum", for: Keys.safetyContact)
        try model.set(true, for: Keys.safetyAlerts)
        expectEntry(.notice, "settings-ui", "Turned privacy.read-receipts off by setting")
        expectEntry(.notice, "settings-ui", "Changed appearance.text-size by setting")
        expectEntry(.notice, "settings-ui", "Set appearance.theme to option <id:")
        expectEntry(.notice, "settings-ui", "Changed profile.status by setting")
        expectEntry(.notice, "settings-ui", "Changed safety.contact by setting; its value is private")
        expectEntry(.notice, "settings-ui", "Changed safety.alerts by setting; its value is private")
        for entry in entries(about: Keys.safetyAlerts) {
            #expect(entry.message.contains(/\b(on|off|true|false)\b/) == false, "\(entry.message)")
        }
        for entry in entries(about: Keys.textSize) {
            #expect(entry.message.contains("1.5") == false, "\(entry.message)")
        }
        expectNoOptionIDs()
        expectNothingPersonal()
    }

    @Test("A number is never written, nor an option ID an app built at run time from an account")
    func valuesThatCanBePersonal() throws {
        let accounts = ["zebra@example.com", "ada@example.com"]
        let model = world.model([SettingsSection("money", title: "Money", settings: [
            .number("money.limit", title: "Spending limit", in: 0...10_000, step: 1, default: 100),
            .choice(
                "money.account", title: "Account",
                options: accounts.map { SettingOption($0, title: "\($0)") }, default: accounts[1]
            )
        ])])
        try model.set(4321, for: "money.limit")
        try model.set(.text(accounts[0]), for: "money.account")
        expectEntry(.notice, "settings-ui", "Changed money.limit by setting")
        expectEntry(.notice, "settings-ui", "Set money.account to option <id:")
        for entry in world.sink.entries {
            #expect(entry.message.contains("4321") == false, "\(entry.message)")
            #expect(entry.message.contains("example.com") == false, "\(entry.message)")
        }
        expectNothingPersonal()
    }

    @Test("The model logs refusals as warnings, and values it already holds as debug")
    func refusals() throws {
        let model = world.model()
        _ = try? model.set("zebra", for: Keys.theme)
        _ = try? model.set("Zebra is a status far too long", for: Keys.status)
        _ = try? model.set(true, for: "nobody.has-this")
        _ = try? model.set(true, for: Keys.help)
        try model.set("system", for: Keys.theme)
        expectEntry(.warning, "settings-ui", "Refused a value for appearance.theme: SettingsError.unknownOption")
        expectEntry(.warning, "settings-ui", "Refused a value for profile.status: SettingsError.tooLong")
        _ = try? model.set("dark", for: Keys.theme)
        try model.set("system", for: Keys.theme)
        expectEntry(.debug, "settings-ui", "Removed the stored value of appearance.theme: it's back to its default")
        expectEntry(.warning, "settings-ui", "Refused nobody.has-this: no section has it")
        expectEntry(.warning, "settings-ui", "Refused help.guide: it holds no value")
        expectEntry(.debug, "settings-ui", "appearance.theme already holds that value; nothing saved")
        expectNothingPersonal()
    }

    @Test("The model logs what's shown when a dependency or the search changes it")
    func shown() throws {
        let model = world.model()
        try model.set(false, for: Keys.notificationsOn)
        expectEntry(.debug, "settings-ui", "Showing 11 settings, 13 before")
        model.searchText = "zebra"
        expectEntry(.debug, "settings-ui", "Search shows 0 settings in 0 sections")
        model.searchText = ""
        expectEntry(.debug, "settings-ui", "Search cleared; showing 11 settings")
        expectNothingPersonal()
    }

    @Test("The model logs resets, as an action and a notice per setting moved")
    func resets() throws {
        let model = world.model()
        try model.set("Zebra Mum", for: Keys.safetyContact)
        try model.set(true, for: Keys.typing)
        model.reset()
        expectEntry(.info, "settings-ui", "Resetting 10 settings to their defaults")
        expectEntry(.notice, "settings-ui", "Turned privacy.typing off by reset")
        expectEntry(.notice, "settings-ui", "Changed safety.contact by reset; its value is private")
        try model.reset(Keys.theme)
        expectEntry(.info, "settings-ui", "Resetting appearance.theme to its default")
        expectNothingPersonal()
    }

    @Test("The model logs following its changes, and a follower stopping")
    func streams() async {
        let model = world.model()
        let stream = model.updates()
        _ = model.updates()
        expectEntry(.debug, "settings-ui", "A change stream started; 1 following")
        expectEntry(.debug, "settings-ui", "A change stream started; 2 following")
        let follower = Task.detached {
            for await _ in stream {}
        }
        follower.cancel()
        await follower.value
        expectEntry(.debug, "settings-ui", "A change stream ended; 1 following")
    }

    @Test("The model logs a kit following a setting and stopping, and refuses to follow one without a value")
    func following() async {
        let model = world.model()
        let typing = model.values(for: Keys.typing)
        let theme = model.values(for: Keys.theme)
        expectEntry(.debug, "settings-ui", "A stream of privacy.typing's values started; 1 following")
        expectEntry(.debug, "settings-ui", "A stream of appearance.theme's values started; 2 following")
        let follower = Task.detached {
            for await _ in typing {}
        }
        follower.cancel()
        await follower.value
        expectEntry(.debug, "settings-ui", "A stream of privacy.typing's values ended; 1 following")
        _ = model.values(for: "nobody.has-this")
        _ = model.values(for: Keys.help)
        expectEntry(.warning, "settings-ui", "Refused nobody.has-this: no section has it")
        expectEntry(.warning, "settings-ui", "Refused help.guide: it holds no value")
        var stillFollowing = theme.makeAsyncIterator()
        #expect(await stillFollowing.next() == "system")
        expectNoOptionIDs()
    }

    // MARK: Export and import

    @Test("The model logs exports and imports by their counts, and refuses bad imports with a warning")
    func transfer() throws {
        let model = world.model()
        try model.set("Zebra", for: Keys.status)
        try model.set("Zebra Mum", for: Keys.safetyContact)
        let data = model.exportValues()
        expectEntry(.info, "settings-ui", "Exported 1 settings the person changed; left out 1 private ones")

        let json = #"""
            {"format":1,"values":{"appearance.theme":"zebra","privacy.typing":true,"safety.contact":"Zebra",
            "zebra.unknown":true,"profile.status":"Zebra"}}
            """#
        try model.importValues(from: Data(json.utf8))
        expectEntry(.info, "settings-ui", "Imported 5 values: 1 changed, 1 unchanged, 1 unknown")
        expectEntry(.notice, "settings-ui", "Changed safety.contact by setting; its value is private")
        expectEntry(.warning, "settings-ui", "The import had 1 values that don't fit their settings; kept those")
        expectEntry(.warning, "settings-ui", "The import had 1 values for private settings; left them out")
        expectEntry(.notice, "settings-ui", "Turned privacy.typing on by import")

        _ = try? model.importValues(from: Data("zebra".utf8))
        expectEntry(.warning, "settings-ui", "Refused an import of 5 bytes: SettingsError.unreadableExport")
        _ = try? model.importValues(from: data)
        expectNothingPersonal()
    }

    // MARK: Accounting

    @Test("Every entry the kit writes is driven by a test here, or listed with the reason it isn't")
    func undriven() throws {
        let files = LogCoverage.categories.keys.map(\.self) + LogCoverage.ownersCategory.keys
        var sources = ""
        for file in files {
            sources += try PublicTypes.sourceText(ofFile: file)
        }
        for fragment in LogCoverage.undrivenEntries.keys {
            #expect(sources.contains(fragment), "\(fragment) isn't in the sources any more")
        }
    }
}
