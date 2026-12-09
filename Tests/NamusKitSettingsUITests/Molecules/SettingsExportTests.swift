import Foundation
import Testing
@testable import NamusKitSettingsUI

struct SettingsExportTests {
    @Test("An export is a plain JSON object of keys and values, sorted")
    func encoding() {
        let export = SettingsExport(values: ["b.size": 1.5, "a.on": true, "c.theme": "dark"])
        let json = String(bytes: export.encoded(), encoding: .utf8)
        #expect(json == #"{"format":1,"values":{"a.on":true,"b.size":1.5,"c.theme":"dark"}}"#)
    }

    @Test("An export reads back as it was written")
    func roundTrip() throws {
        let export = SettingsExport(values: ["a.on": false, "b.size": 2, "c.text": "a/b \"quoted\""])
        #expect(try SettingsExport(decoding: export.encoded()) == export)
    }

    @Test("An empty export reads back empty")
    func empty() throws {
        let export = SettingsExport(values: [:])
        #expect(try SettingsExport(decoding: export.encoded()).values.isEmpty)
    }

    @Test("Values that can't be read are kept as missing; the rest are read")
    func lenientValues() throws {
        let json = #"{"format":1,"values":{"a":null,"b":{"x":1},"c":[true],"d":true}}"#
        let export = try SettingsExport(decoding: Data(json.utf8))
        #expect(export.values.count == 4)
        #expect(export.values["a"] == .some(nil))
        #expect(export.values["b"] == .some(nil))
        #expect(export.values["c"] == .some(nil))
        #expect(export.values["d"] == .some(.bool(true)))
    }

    @Test("Fields an export doesn't know are passed over")
    func extraFields() throws {
        let json = #"{"format":1,"made":"elsewhere","values":{"a":1}}"#
        #expect(try SettingsExport(decoding: Data(json.utf8)).values == ["a": .number(1)])
    }

    @Test("Data that isn't an export is refused", arguments: [
        "", "not json", "[]", "{}", #"{"values":{}}"#, #"{"format":"1","values":{}}"#, #"{"format":1}"#,
        #"{"format":1,"values":[]}"#, #"{"format":0,"values":{}}"#, #"{"format":-3,"values":{}}"#
    ])
    func unreadable(json: String) {
        #expect(throws: SettingsError.unreadableExport) { try SettingsExport(decoding: Data(json.utf8)) }
    }

    @Test("An export from a newer format is refused as unsupported")
    func newerFormat() {
        let json = #"{"format":2,"values":{"a":true}}"#
        #expect(throws: SettingsError.unsupportedFormat) { try SettingsExport(decoding: Data(json.utf8)) }
    }

    @Test("Data larger than any export is refused before it's read")
    func tooLarge() {
        var data = Data(#"{"format":1,"values":{"a":""#.utf8)
        data.append(Data(repeating: UInt8(ascii: "x"), count: SettingsExport.maximumSize))
        data.append(Data(#""}}"#.utf8))
        #expect(throws: SettingsError.unreadableExport) { try SettingsExport(decoding: data) }
    }
}
