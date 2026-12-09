import Foundation
import Testing
@testable import NamusKitSettingsUI

@MainActor
struct SettingsModelTransferTests {
    let world = World()

    /// The export's values, read as JSON.
    func exportedValues(_ data: Data) throws -> [String: Any] {
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["format"] as? Int == 1)
        return try #require(object["values"] as? [String: Any])
    }

    @Test("An export holds only what the person changed, never private settings, links, actions or info")
    func export() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set(false, for: Keys.readReceipts)
        try model.set(3, for: Keys.previewLines)
        try model.set("Zebra Mum", for: Keys.safetyContact)
        try model.set(true, for: Keys.safetyAlerts)
        let data = model.exportValues()
        let values = try exportedValues(data)
        #expect(Set(values.keys) == ["appearance.theme", "privacy.read-receipts", "notifications.preview-lines"])
        #expect(values["appearance.theme"] as? String == "dark")
        #expect(values["privacy.read-receipts"] as? Bool == false)
        let json = try #require(String(bytes: data, encoding: .utf8))
        #expect(json.contains("Zebra") == false)
        #expect(json.contains("safety") == false)
    }

    @Test("An export from a model holding only defaults is empty")
    func defaultsOnly() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set("system", for: Keys.theme)
        let json = try #require(String(bytes: model.exportValues(), encoding: .utf8))
        #expect(json == #"{"format":1,"values":{}}"#)
    }

    @Test("A stored value read back is exported; a stored value that no longer fits isn't")
    func exportsWhatWasRead() throws {
        try world.storeValue("dark", for: Keys.theme)
        try world.storeValue(9, for: Keys.textSize)
        let values = try exportedValues(world.model().exportValues())
        #expect(Set(values.keys) == ["appearance.theme"])
    }

    @Test("An import of a target's default removes the person's value from the store")
    func importDefault() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        let result = try model.importValues(from: Data(#"{"format":1,"values":{"appearance.theme":"system"}}"#.utf8))
        #expect(result.changed == [Keys.theme])
        #expect(model.value(for: Keys.theme) == "system")
        #expect(world.store.load("settings." + Keys.theme.rawValue) == nil)
    }

    @Test("Settings an import doesn't carry keep their values")
    func importLeavesOthers() throws {
        let model = world.model()
        try model.set(true, for: Keys.typing)
        try model.importValues(from: Data(#"{"format":1,"values":{"appearance.theme":"dark"}}"#.utf8))
        #expect(model.isOn(Keys.typing))
        #expect(world.storedValue(for: Keys.typing) == true)
    }

    @Test("An export imported into a fresh model gives it the same settings")
    func roundTrip() throws {
        let source = world.model()
        try source.set("dark", for: Keys.theme)
        try source.set(1.5, for: Keys.textSize)
        try source.set(false, for: Keys.readReceipts)
        try source.set("Out", for: Keys.status)

        let other = World()
        let target = other.model()
        let result = try target.importValues(from: source.exportValues())
        #expect(result.changed == [Keys.textSize, Keys.theme, Keys.readReceipts, Keys.status])
        #expect(result.unchanged.isEmpty)
        #expect(result.rejected.isEmpty)
        #expect(result.unknown.isEmpty)
        #expect(result.refusedPrivate.isEmpty)
        #expect(try target.importValues(from: source.exportValues()).unchanged == result.changed)
        #expect(target.value(for: Keys.theme) == "dark")
        #expect(target.value(for: Keys.textSize) == 1.5)
        #expect(!target.isOn(Keys.readReceipts))
        #expect(other.storedValue(for: Keys.theme) == "dark")
        #expect(other.storedValue(for: Keys.status) == "Out")
    }

    @Test("An import takes what fits and counts what it leaves out")
    func partial() throws {
        let model = world.model()
        let json = #"""
            {"format":1,"values":{
                "appearance.theme":"sepia",
                "appearance.text-size":1.6,
                "privacy.typing":true,
                "privacy.read-receipts":null,
                "safety.contact":"Zebra Mum",
                "safety.alerts":true,
                "help.guide":"x",
                "gone.setting":true
            }}
            """#
        let result = try model.importValues(from: Data(json.utf8))
        #expect(result.changed == [Keys.textSize, Keys.typing])
        #expect(result.rejected == [Keys.theme, Keys.readReceipts])
        #expect(result.unknown == ["gone.setting", Keys.help])
        #expect(result.refusedPrivate == [Keys.safetyAlerts, Keys.safetyContact])
        #expect(result.unchanged.isEmpty)
        #expect(model.value(for: Keys.textSize) == 1.5)
        #expect(model.isOn(Keys.typing))
        #expect(model.value(for: Keys.theme) == "system")
        #expect(model.value(for: Keys.safetyContact) == "")
        #expect(!model.isOn(Keys.safetyAlerts))
        #expect(world.storedValue(for: Keys.safetyContact) == nil)
    }

    @Test("An unreadable or newer import is refused, and nothing changes")
    func refused() throws {
        let model = world.model()
        #expect(throws: SettingsError.unreadableExport) { try model.importValues(from: Data("nope".utf8)) }
        let newer = #"{"format":9,"values":{"privacy.typing":true}}"#
        #expect(throws: SettingsError.unsupportedFormat) { try model.importValues(from: Data(newer.utf8)) }
        #expect(!model.isOn(Keys.typing))
        #expect(world.storedValue(for: Keys.typing) == nil)
    }

    @Test("Each value an import takes is a change")
    func importChanges() async throws {
        let model = world.model()
        let changes = model.updates()
        try model.importValues(from: Data(#"{"format":1,"values":{"privacy.typing":true}}"#.utf8))
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.typing, value: true, cause: .import))
    }
}
