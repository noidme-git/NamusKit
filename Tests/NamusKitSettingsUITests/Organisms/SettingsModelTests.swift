import Foundation
import NamusKitCore
import Testing
@testable import NamusKitSettingsUI

@MainActor
struct SettingsModelTests {
    let world = World()

    // MARK: Loading

    @Test("A new model holds every default, and nothing for links, actions and info")
    func defaults() {
        let model = world.model()
        #expect(model.value(for: Keys.theme) == "system")
        #expect(model.value(for: Keys.textSize) == 1)
        #expect(model.value(for: Keys.status) == "Available")
        #expect(model.isOn(Keys.readReceipts))
        #expect(!model.isOn(Keys.typing))
        #expect(model.value(for: Keys.safetyContact) == "")
        #expect(model.value(for: Keys.help) == nil)
        #expect(model.value(for: Keys.clearCache) == nil)
        #expect(model.value(for: Keys.version) == nil)
        #expect(model.value(for: "nobody.has-this") == nil)
        #expect(!model.isOn(Keys.theme))
        #expect(!model.isOn("nobody.has-this"))
    }

    @Test("A new model reads the person's values from the store, under the namespace")
    func readsStore() throws {
        try world.storeValue("dark", for: Keys.theme)
        try world.storeValue(false, for: Keys.readReceipts)
        try world.storeValue(1.5, for: Keys.textSize)
        let model = world.model()
        #expect(model.value(for: Keys.theme) == "dark")
        #expect(!model.isOn(Keys.readReceipts))
        #expect(model.value(for: Keys.textSize) == 1.5)
    }

    @Test("Another namespace keeps settings apart from the app's other values")
    func namespace() throws {
        world.store.save(try JSONEncoder().encode(SettingValue.text("dark")), to: "prefs." + Keys.theme.rawValue)
        let model = SettingsModel(registry: world.registry(), store: world.store, namespace: "prefs", log: world.log)
        #expect(model.value(for: Keys.theme) == "dark")
        try model.set("light", for: Keys.theme)
        let light = try JSONEncoder().encode(SettingValue.text("light"))
        #expect(world.store.load("prefs." + Keys.theme.rawValue) == light)
        #expect(world.storedValue(for: Keys.theme) == nil)
    }

    @Test("A stored value that can't be read, or no longer fits, gives way to the default and stays in the store")
    func badStoredValues() throws {
        world.store.save(Data("{not json".utf8), to: "settings." + Keys.typing.rawValue)
        try world.storeValue("sepia", for: Keys.theme)
        try world.storeValue(9, for: Keys.textSize)
        try world.storeValue("text", for: Keys.readReceipts)
        let model = world.model()
        #expect(!model.isOn(Keys.typing))
        #expect(model.value(for: Keys.theme) == "system")
        #expect(model.value(for: Keys.textSize) == 1)
        #expect(model.isOn(Keys.readReceipts))
        #expect(world.storedValue(for: Keys.theme) == "sepia")
    }

    @Test("A stored value is kept as its setting keeps it: rounded and trimmed")
    func storedValuesAreTidied() throws {
        try world.storeValue(1.3, for: Keys.textSize)
        try world.storeValue("  Busy\n", for: Keys.status)
        let model = world.model()
        #expect(model.value(for: Keys.textSize) == 1.25)
        #expect(model.value(for: Keys.status) == "Busy")
    }

    @Test("Loading again takes in what something else changed, as changes")
    func loadAgain() async throws {
        let model = world.model()
        let changes = model.updates()
        try world.storeValue("dark", for: Keys.theme)
        try world.storeValue(true, for: Keys.readReceipts)
        model.load()
        #expect(model.value(for: Keys.theme) == "dark")
        try model.set(true, for: Keys.typing)
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.theme, value: "dark", cause: .load))
        // The read receipts' stored value is its default, which changes nothing: the next change is the later one.
        #expect(await iterator.next() == SettingChange(key: Keys.typing, value: true, cause: .set))
    }

    // MARK: Setting

    @Test("Setting a value keeps it and saves it at once")
    func set() throws {
        let model = world.model()
        try model.set(false, for: Keys.readReceipts)
        try model.set("dark", for: Keys.theme)
        try model.set(1.75, for: Keys.textSize)
        try model.set("Out", for: Keys.status)
        #expect(!model.isOn(Keys.readReceipts))
        #expect(model.value(for: Keys.theme) == "dark")
        #expect(world.storedValue(for: Keys.readReceipts) == false)
        #expect(world.storedValue(for: Keys.theme) == "dark")
        #expect(world.storedValue(for: Keys.textSize) == 1.75)
        #expect(world.storedValue(for: Keys.status) == "Out")

        let again = world.model()
        #expect(again.value(for: Keys.theme) == "dark")
        #expect(!again.isOn(Keys.readReceipts))
    }

    @Test("A value is kept as its setting keeps it")
    func tidied() throws {
        let model = world.model()
        try model.set(1.1, for: Keys.textSize)
        try model.set("  Away \n now ", for: Keys.status)
        #expect(model.value(for: Keys.textSize) == 1)
        #expect(model.value(for: Keys.status) == "Away now")
        #expect(world.storedValue(for: Keys.status) == "Away now")
    }

    @Test("A value that doesn't fit is refused, and nothing changes")
    func refused() throws {
        let model = world.model()
        #expect(throws: SettingsError.unknownOption(Keys.theme)) { try model.set("sepia", for: Keys.theme) }
        #expect(throws: SettingsError.outOfRange(Keys.textSize)) { try model.set(3, for: Keys.textSize) }
        #expect(throws: SettingsError.tooLong(Keys.status, maximumLength: 20)) {
            try model.set("A status much too long to keep", for: Keys.status)
        }
        #expect(throws: SettingsError.empty(Keys.status)) { try model.set(" ", for: Keys.status) }
        #expect(throws: SettingsError.typeMismatch(Keys.readReceipts)) { try model.set(1, for: Keys.readReceipts) }
        #expect(throws: SettingsError.unknownKey("nobody.has-this")) { try model.set(true, for: "nobody.has-this") }
        #expect(throws: SettingsError.holdsNoValue(Keys.help)) { try model.set("x", for: Keys.help) }
        #expect(throws: SettingsError.holdsNoValue(Keys.version)) { try model.set("2.0", for: Keys.version) }
        #expect(model.value(for: Keys.theme) == "system")
        #expect(world.storedValue(for: Keys.theme) == nil)
        #expect(world.storedValue(for: Keys.textSize) == nil)
    }

    @Test("Setting the value a setting holds saves nothing and changes nothing")
    func unchanged() throws {
        let model = world.model()
        try model.set("system", for: Keys.theme)
        try model.set(1.05, for: Keys.textSize)
        #expect(world.storedValue(for: Keys.theme) == nil)
        #expect(world.storedValue(for: Keys.textSize) == nil)
    }

    @Test("Setting a value back to its default removes it from the store, so a later default reaches the person")
    func backToDefault() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set(false, for: Keys.readReceipts)
        #expect(world.storedValue(for: Keys.theme) == "dark")
        try model.set("system", for: Keys.theme)
        try model.set(true, for: Keys.readReceipts)
        #expect(world.store.load("settings." + Keys.theme.rawValue) == nil)
        #expect(world.store.load("settings." + Keys.readReceipts.rawValue) == nil)
        #expect(model.value(for: Keys.theme) == "system")

        // The next version turns read receipts off by default; nobody chose them, so everyone gets the new default.
        let nextVersion = Sample.sections().map { section in
            guard section.id == "privacy" else { return section }
            var changed = section
            changed.settings[0] = .toggle(Keys.readReceipts, title: "Read receipts", default: false)
            return changed
        }
        #expect(!world.model(nextVersion).isOn(Keys.readReceipts))
    }

    @Test("Private settings are stored like any other")
    func privateStored() throws {
        let model = world.model()
        try model.set("Zebra Mum", for: Keys.safetyContact)
        try model.set(true, for: Keys.safetyAlerts)
        #expect(world.storedValue(for: Keys.safetyContact) == "Zebra Mum")
        #expect(world.model().isOn(Keys.safetyAlerts))
    }

    // MARK: Reset

    @Test("Resetting puts every setting, private ones too, back to its default, and empties the store")
    func resetAll() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set(false, for: Keys.notificationsOn)
        try model.set("Zebra Mum", for: Keys.safetyContact)
        model.reset()
        #expect(model.value(for: Keys.theme) == "system")
        #expect(model.isOn(Keys.notificationsOn))
        #expect(model.value(for: Keys.safetyContact) == "")
        for key in [Keys.theme, Keys.notificationsOn, Keys.safetyContact] {
            #expect(world.storedValue(for: key) == nil)
        }
        #expect(model.isShown(Keys.preview))
    }

    @Test("Resetting removes a stored value that no longer fits, too")
    func resetRemovesStale() throws {
        try world.storeValue("sepia", for: Keys.theme)
        let model = world.model()
        model.reset()
        #expect(world.storedValue(for: Keys.theme) == nil)
    }

    @Test("Resetting one setting leaves the others")
    func resetOne() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set(true, for: Keys.typing)
        try model.reset(Keys.theme)
        #expect(model.value(for: Keys.theme) == "system")
        #expect(model.isOn(Keys.typing))
        #expect(world.storedValue(for: Keys.theme) == nil)
        #expect(world.storedValue(for: Keys.typing) == true)
        #expect(throws: SettingsError.unknownKey("nobody.has-this")) { try model.reset("nobody.has-this") }
        #expect(throws: SettingsError.holdsNoValue(Keys.clearCache)) { try model.reset(Keys.clearCache) }
    }

    // MARK: What's shown

    @Test("Sections are shown in order, each with its settings shown by their conditions")
    func sections() {
        let model = world.model()
        #expect(model.sections.map(\.id) == ["appearance", "profile", "privacy", "notifications", "safety", "about"])
        #expect(model.sections.reduce(0) { $0 + $1.settings.count } == 13)
    }

    @Test("Turning a switch off hides what depends on it, down the chain, and on shows it again")
    func dependencies() throws {
        let model = world.model()
        try model.set(false, for: Keys.notificationsOn)
        let notifications = model.sections.first { $0.id == "notifications" }
        #expect(notifications?.settings.map(\.key) == [Keys.notificationsOn])
        #expect(!model.isShown(Keys.preview))
        #expect(!model.isShown(Keys.previewLines))
        #expect(model.isShown(Keys.notificationsOn))

        try model.set(true, for: Keys.notificationsOn)
        try model.set(false, for: Keys.preview)
        #expect(model.isShown(Keys.preview))
        #expect(!model.isShown(Keys.previewLines))
        #expect(!model.isShown("nobody.has-this"))
    }

    @Test("A hidden setting keeps its value, and can still be set")
    func hiddenKeepsValue() throws {
        let model = world.model()
        try model.set(4, for: Keys.previewLines)
        try model.set(false, for: Keys.notificationsOn)
        try model.set(3, for: Keys.previewLines)
        try model.set(true, for: Keys.notificationsOn)
        #expect(model.value(for: Keys.previewLines) == 3)
    }

    @Test("A section with nothing to show is left out")
    func emptySectionsLeftOut() throws {
        let model = world.model([
            SettingsSection("main", title: "Main", settings: [.toggle("main.on", title: "On", default: false)]),
            SettingsSection("extra", title: "Extra", settings: [
                .toggle("extra.a", title: "A", default: true, shownWhen: .isOn("main.on"))
            ]),
            SettingsSection("blank", title: "Blank", settings: [])
        ])
        #expect(model.sections.map(\.id) == ["main"])
        try model.set(true, for: "main.on")
        #expect(model.sections.map(\.id) == ["main", "extra"])
    }

    @Test("Search keeps the matching settings that are shown")
    func search() throws {
        let model = world.model()
        model.searchText = "show"
        #expect(model.sections.map(\.id) == ["notifications"])
        #expect(model.sections.first?.settings.map(\.key) == [Keys.notificationsOn, Keys.preview])
        try model.set(false, for: Keys.notificationsOn)
        #expect(model.sections.first?.settings.map(\.key) == [Keys.notificationsOn])
        model.searchText = "zzz"
        #expect(model.sections.isEmpty)
        model.searchText = ""
        #expect(model.sections.count == 6)
    }

    @Test("A search of only spaces shows everything, as no search does")
    func searchOfSpaces() {
        let model = world.model()
        model.searchText = "typing"
        #expect(model.sections.map(\.id) == ["privacy"])
        model.searchText = "  \t "
        #expect(model.sections.map(\.id) == ["appearance", "profile", "privacy", "notifications", "safety", "about"])
        #expect(model.sections.reduce(0) { $0 + $1.settings.count } == 13)
    }
}
