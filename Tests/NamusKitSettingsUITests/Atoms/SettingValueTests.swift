import Foundation
import Testing
@testable import NamusKitSettingsUI

struct SettingValueTests {
    @Test("Literals make the value of their kind")
    func literals() {
        let isOn: SettingValue = true
        let half: SettingValue = 0.5
        let three: SettingValue = 3
        let dark: SettingValue = "dark"
        #expect(isOn == .bool(true))
        #expect(half == .number(0.5))
        #expect(three == .number(3))
        #expect(dark == .text("dark"))
    }

    @Test("Each accessor reads only its own kind")
    func accessors() {
        #expect(SettingValue.bool(true).boolValue == true)
        #expect(SettingValue.bool(true).numberValue == nil)
        #expect(SettingValue.number(2).numberValue == 2)
        #expect(SettingValue.number(2).textValue == nil)
        #expect(SettingValue.text("a").textValue == "a")
        #expect(SettingValue.text("a").boolValue == nil)
    }

    @Test("A value encodes as the plain JSON value it is", arguments: [
        (SettingValue.bool(true), "true"),
        (SettingValue.bool(false), "false"),
        (SettingValue.number(0.5), "0.5"),
        (SettingValue.number(3), "3"),
        (SettingValue.text("dark"), "\"dark\"")
    ])
    func encodesPlainly(value: SettingValue, json: String) throws {
        let data = try JSONEncoder().encode(value)
        #expect(String(bytes: data, encoding: .utf8) == json)
        #expect(try JSONDecoder().decode(SettingValue.self, from: data) == value)
    }

    @Test("Booleans and numbers stay apart when read back")
    func booleansAreNotNumbers() throws {
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("1".utf8)) == .number(1))
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("0".utf8)) == .number(0))
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("true".utf8)) == .bool(true))
        #expect(try JSONDecoder().decode(SettingValue.self, from: Data("\"true\"".utf8)) == .text("true"))
    }

    @Test("Null, arrays and objects aren't values", arguments: ["null", "[1]", "{\"a\":1}"])
    func notValues(json: String) {
        #expect(throws: (any Error).self) {
            try JSONDecoder().decode(SettingValue.self, from: Data(json.utf8))
        }
    }
}

struct SettingKeyTests {
    @Test("A key is its text, as a literal or a string")
    func text() {
        let key: SettingKey = "privacy.read-receipts"
        #expect(key.rawValue == "privacy.read-receipts")
        #expect(key == SettingKey("privacy.read-receipts"))
        #expect(key == SettingKey(rawValue: "privacy.read-receipts"))
        #expect(key.description == "privacy.read-receipts")
    }

    @Test("A key encodes as a plain string")
    func encoding() throws {
        let data = try JSONEncoder().encode(SettingKey("a.b"))
        #expect(String(bytes: data, encoding: .utf8) == "\"a.b\"")
        #expect(try JSONDecoder().decode(SettingKey.self, from: data) == "a.b")
    }

    @Test("Keys order by their text")
    func order() {
        #expect([SettingKey("b"), "a.z", "a"].sorted() == ["a", "a.z", "b"])
    }

    @Test("A key is valid unless empty or holding spaces or line breaks", arguments: [
        ("a", true), ("privacy.read-receipts", true), ("ü.é", true),
        ("", false), ("a b", false), (" a", false), ("a\n", false), ("a\tb", false)
    ])
    func validity(text: String, isValid: Bool) {
        #expect(SettingKey(text).isValid == isValid)
    }
}
