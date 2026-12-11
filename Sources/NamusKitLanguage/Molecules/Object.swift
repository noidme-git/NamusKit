import Foundation
import NamusKitWire

/// A JSON value and where it is, with readers that assume the shape check has run.
struct Object {
    let json: JSONValue
    let pointer: JSONPointer

    init(_ json: JSONValue, at pointer: JSONPointer) {
        self.json = json
        self.pointer = pointer
    }

    private var members: [String: JSONValue] {
        if case .object(let members) = json { return members }
        return [:]
    }

    var sortedMembers: [(String, Object)] {
        members.sorted { $0.key < $1.key }.map { ($0.key, Object($0.value, at: pointer.appending($0.key))) }
    }

    var elements: [Object] {
        guard case .array(let elements) = json else { return [] }
        return elements.enumerated().map { Object($0.element, at: pointer.appending($0.offset)) }
    }

    var elementValues: [Object] { elements }

    var strings: [String] { elements.map(\.stringValue) }

    var stringValue: String {
        if case .string(let text) = json { return text }
        return ""
    }

    var numberValue: Double {
        if case .number(let number) = json { return number }
        return 0
    }

    var version: FormatVersion { FormatVersion(string(FileFormat.versionKey)) ?? .current }

    func member(_ name: String) -> Object { Object(members[name] ?? .null, at: pointer.appending(name)) }
    func optional(_ name: String) -> Object? { members[name].map { Object($0, at: pointer.appending(name)) } }
    func object(_ name: String) -> Object { member(name) }
    func optionalObject(_ name: String) -> Object? { optional(name) }
    func array(_ name: String) -> [Object] { member(name).elements }
    func string(_ name: String) -> String { member(name).stringValue }
    func optionalString(_ name: String) -> String? { optional(name)?.stringValue }
    func bool(_ name: String) -> Bool { optionalBool(name) ?? false }

    func optionalBool(_ name: String) -> Bool? {
        if case .bool(let flag)? = members[name] { return flag }
        return nil
    }

    func number(_ name: String) -> Double { member(name).numberValue }
    func integer(_ name: String) -> Int { optionalInteger(name) ?? 0 }

    func optionalInteger(_ name: String) -> Int? {
        guard case .number(let number)? = members[name], let integer = Int(exactly: number) else { return nil }
        return integer
    }

    func identifier(_ name: String) -> Identifier { Identifier(rawValue: string(name)) ?? "invalid" }
    func optionalIdentifier(_ name: String) -> Identifier? { optionalString(name).flatMap(Identifier.init(rawValue:)) }
    func qualifiedName(_ name: String) -> QualifiedName { QualifiedName(rawValue: string(name)) ?? "invalid" }

    /// The members keyed by identifier, each transformed.
    func identifierMap<Element>(_ transform: (Object) -> Element) -> [Identifier: Element] {
        var result: [Identifier: Element] = [:]
        for (key, value) in sortedMembers {
            if let identifier = Identifier(rawValue: key) { result[identifier] = transform(value) }
        }
        return result
    }
}
