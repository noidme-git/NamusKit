import Foundation
import NamusKitWire

/// Writes the JSON Schemas (draft 2020-12) of every file kind, from the same shapes the ``DefinitionReader`` checks,
/// so what an editor suggests and what a project is held to can't drift apart.
///
/// The shared shapes go in `common.schema.json`, and each file kind's schema, such as `screen.schema.json`, refers to
/// them by a relative reference, so the files work from any folder an editor reads them in.
///
/// ```swift
/// for (name, bytes) in SchemaWriter().files() {
///     try bytes.write(to: folder.appending(path: name))
/// }
/// ```
public struct SchemaWriter: Sendable {
    /// The name of the schema holding the shapes every file kind shares.
    public static let commonFile = "common.schema.json"

    /// A schema writer.
    public init() {}

    /// Every schema, by file name: `common.schema.json`, and `<kind>.schema.json` for each file kind. The bytes are
    /// the same on every run.
    public func files() -> [String: Data] {
        var files = [Self.commonFile: JSONText.pretty(commonSchema())]
        for kind in Grammar.kinds {
            files["\(kind).schema.json"] = JSONText.pretty(schema(ofKind: kind))
        }
        return files
    }

    /// The schema of the shared shapes.
    func commonSchema() -> JSONValue {
        var definitions: [String: JSONValue] = [:]
        for (name, shape) in Grammar.definitions {
            definitions[name] = schema(shape, references: "#/$defs/")
        }
        definitions["comment"] = schema(.string(Grammar.comment), references: "#/$defs/")
        return .object([
            "$schema": "https://json-schema.org/draft/2020-12/schema",
            "title": .string("\(FileFormat.title) \(FormatVersion.current): the shapes every file kind shares"),
            "$defs": .object(definitions)
        ])
    }

    /// The schema of one file kind.
    func schema(ofKind kind: String) -> JSONValue {
        guard let shape = Grammar.files[kind],
              case .object(var members) = schema(shape, references: "\(Self.commonFile)#/$defs/") else { return .null }
        members["$schema"] = "https://json-schema.org/draft/2020-12/schema"
        members["title"] = .string("\(FileFormat.title) \(FormatVersion.current): a \(kind) file")
        return .object(members)
    }

    // MARK: Shapes

    private func schema(_ shape: Shape, references prefix: String) -> JSONValue {
        switch shape {
        case .boolean, .null, .integer, .number, .string, .choice, .constant:
            return scalar(shape)
        case .array(let element, let minimum, let maximum, let isUnique):
            var members: [String: JSONValue] = [
                "type": "array",
                "items": schema(element, references: prefix),
                "maxItems": .number(Double(maximum))
            ]
            if minimum > 0 { members["minItems"] = .number(Double(minimum)) }
            if isUnique { members["uniqueItems"] = true }
            return .object(members)
        case .map(let keys, let values, let minimum, let maximum):
            var members: [String: JSONValue] = [
                "type": "object",
                "propertyNames": string(keys),
                "additionalProperties": schema(values, references: prefix),
                "maxProperties": .number(Double(maximum))
            ]
            if minimum > 0 { members["minProperties"] = .number(Double(minimum)) }
            return .object(members)
        case .object(let object):
            return self.object(object, references: prefix, tag: nil)
        case .oneOf(let alternatives):
            return ["oneOf": .array(alternatives.map { schema($0, references: prefix) })]
        case .tagged(let tagged):
            return self.tagged(tagged, references: prefix)
        case .reference(let name):
            return ["$ref": .string(prefix + name)]
        }
    }

    /// The schema of a shape that holds no other shape: a boolean, null, a number, a string, a choice or a constant.
    private func scalar(_ shape: Shape) -> JSONValue {
        switch shape {
        case .boolean:
            return ["type": "boolean"]
        case .integer(let minimum, let maximum):
            var members: [String: JSONValue] = ["type": "integer"]
            if let minimum { members["minimum"] = .number(Double(minimum)) }
            if let maximum { members["maximum"] = .number(Double(maximum)) }
            return .object(members)
        case .number(let minimum, let maximum, let isExclusive):
            var members: [String: JSONValue] = ["type": "number"]
            if let minimum { members[isExclusive ? "exclusiveMinimum" : "minimum"] = .number(minimum) }
            if let maximum { members["maximum"] = .number(maximum) }
            return .object(members)
        case .string(let rule):
            return string(rule)
        case .choice(let choices):
            return ["type": "string", "enum": .array(choices.map(JSONValue.string))]
        case .constant(let text):
            return ["const": .string(text)]
        default:
            return ["type": "null"]
        }
    }

    /// An object with a tag field, one alternative per tag value, and the `otherwise` alternative for every other
    /// value its rule allows.
    private func tagged(_ tagged: TaggedShape, references prefix: String) -> JSONValue {
        var alternatives = tagged.cases.map { value, shape in
            object(shape, references: prefix, tag: (tagged.tag, ["const": .string(value)]))
        }
        if let otherwise = tagged.otherwise {
            var tagSchema = string(otherwise.rule)
            if case .object(var members) = tagSchema {
                Self.refuse(["enum": .array(tagged.cases.map { .string($0.value) })], in: &members)
                tagSchema = .object(members)
            }
            alternatives.append(object(otherwise.shape, references: prefix, tag: (tagged.tag, tagSchema)))
        }
        return ["type": "object", "required": [.string(tagged.tag)], "oneOf": .array(alternatives)]
    }

    /// A closed object: its fields, `$comment`, and nothing else. `tag` replaces one field's schema, as a tagged
    /// shape's case fixes its tag.
    private func object(
        _ object: ObjectShape,
        references prefix: String,
        tag: (name: String, schema: JSONValue)?
    ) -> JSONValue {
        var properties: [String: JSONValue] = [ObjectShape.commentKey: ["$ref": .string(prefix + "comment")]]
        for field in object.fields {
            properties[field.name] =
                field.name == tag?.name ? tag?.schema ?? .null : schema(field.shape, references: prefix)
        }
        var members: [String: JSONValue] = [
            "type": "object",
            "properties": .object(properties),
            "additionalProperties": false
        ]
        let required = object.fields.filter(\.isRequired).map { JSONValue.string($0.name) }
        if !required.isEmpty { members["required"] = .array(required) }
        if !object.exactlyOne.isEmpty {
            members["oneOf"] = .array(
                object.exactlyOne.map { group in ["required": .array(group.map(JSONValue.string))] }
            )
        }
        return .object(members)
    }

    private func string(_ rule: StringRule) -> JSONValue {
        var members: [String: JSONValue] = ["type": "string"]
        if let pattern = rule.pattern { members["pattern"] = .string(pattern) }
        if let excluded = rule.excludedPattern { Self.refuse(["pattern": .string(excluded)], in: &members) }
        if let minimum = rule.minimumLength { members["minLength"] = .number(Double(minimum)) }
        if let maximum = rule.maximumLength { members["maxLength"] = .number(Double(maximum)) }
        members["description"] = .string(rule.explanation)
        return .object(members)
    }

    /// Adds `excluded` to what the schema `members` refuse through `not`, beside anything it already refuses.
    private static func refuse(_ excluded: JSONValue, in members: inout [String: JSONValue]) {
        if let existing = members["not"] {
            members["not"] = ["anyOf": [existing, excluded]]
        } else {
            members["not"] = excluded
        }
    }
}
