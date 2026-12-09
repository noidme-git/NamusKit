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

    @Test("An export holds every setting's current value but private ones, and nothing for links, actions and info")
    func export() throws {
        let model = world.model()
        try model.set("dark", for: Keys.theme)
        try model.set("Zebra Mum", for: Keys.safetyContact)
        try model.set(true, for: Keys.safetyAlerts)
        let data = model.exportValues()
        let values = try exportedValues(data)
        #expect(Set(values.keys) == [
            "appearance.theme", "appearance.text-size", "profile.status", "privacy.read-receipts", "privacy.typing",
            "notifications.on", "notifications.preview", "notifications.preview-lines"
        ])
        #expect(values["appearance.theme"] as? String == "dark")
        let json = try #require(String(bytes: data, encoding: .utf8))
        #expect(json.contains("Zebra") == false)
        #expect(json.contains("safety") == false)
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
        #expect(result.unchanged == 4)
        #expect(result.rejected.isEmpty)
        #expect(result.unknown == 0)
        #expect(result.skippedPrivate == 0)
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
        #expect(result.unknown == 2)
        #expect(result.skippedPrivate == 2)
        #expect(result.unchanged == 0)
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
        let changes = model.changes()
        try model.importValues(from: Data(#"{"format":1,"values":{"privacy.typing":true}}"#.utf8))
        var iterator = changes.makeAsyncIterator()
        #expect(await iterator.next() == SettingChange(key: Keys.typing, value: true, cause: .import))
    }
}
