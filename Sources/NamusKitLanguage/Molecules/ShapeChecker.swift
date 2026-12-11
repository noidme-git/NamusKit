import NamusKitWire

/// Checks a parsed file against its shape, collecting a diagnostic for every place it differs, each with the JSON
/// Pointer to the value.
///
/// Every object is closed: a key its shape doesn't list is an error, at every depth, so nothing can ride along in a
/// key the reader doesn't know. Every number is exact: a whole number must be one, within ±2⁵³.
struct ShapeChecker {
    let file: String
    private(set) var diagnostics: [Diagnostic] = []

    init(file: String) {
        self.file = file
    }

    /// Checks `value` against `shape`.
    mutating func check(_ value: JSONValue, against shape: Shape, at pointer: JSONPointer = .root) {
        diagnostics += Self.problems(value, shape, pointer, file)
    }

    /// Whether `value` fits `shape`, without recording anything.
    static func fits(_ value: JSONValue, _ shape: Shape) -> Bool {
        problems(value, shape, .root, "").isEmpty
    }

    // MARK: Checking

    /// Where a value is checked: the file, and the JSON Pointer to the value.
    private struct Site {
        let file: String
        let pointer: JSONPointer

        func problem(_ code: Diagnostic.Code, _ message: String, at place: JSONPointer? = nil) -> [Diagnostic] {
            [Diagnostic(code, file: file, at: place ?? pointer, message)]
        }
    }

    static func problems(_ value: JSONValue, _ shape: Shape, _ pointer: JSONPointer, _ file: String) -> [Diagnostic] {
        let site = Site(file: file, pointer: pointer)
        switch shape {
        case .reference(let name):
            guard let resolved = Grammar.definitions[name] else {
                return site.problem(.wrongKind, "The grammar has no \(name).")
            }
            return problems(value, resolved, pointer, file)
        case .boolean, .null, .integer, .number, .string, .choice, .constant:
            return scalarProblems(value, shape, site)
        case .array(let element, let minimum, let maximum, let isUnique):
            return arrayProblems(value, of: element, minimum...maximum, isUnique: isUnique, site)
        case .map(let keys, let values, let minimum, let maximum):
            return mapProblems(value, keys: keys, values: values, minimum...maximum, site)
        case .object(let object):
            guard case .object(let members) = value else {
                return site.problem(.wrongKind, "Expected an object, found \(describe(value)).")
            }
            return check(members, object, pointer, file)
        case .oneOf(let alternatives):
            return checkOneOf(value, alternatives, pointer, file)
        case .tagged(let tagged):
            return taggedProblems(value, tagged, site)
        }
    }

    /// The problems of a value whose shape holds no other shape: a boolean, null, a number, a string, a choice or a
    /// constant.
    private static func scalarProblems(_ value: JSONValue, _ shape: Shape, _ site: Site) -> [Diagnostic] {
        switch shape {
        case .boolean:
            guard case .bool = value else {
                return site.problem(.wrongKind, "Expected true or false, found \(describe(value)).")
            }
        case .integer(let minimum, let maximum):
            return integerProblems(value, minimum, maximum, site)
        case .number(let minimum, let maximum, let exclusive):
            return numberProblems(value, minimum, maximum, exclusive: exclusive, site)
        case .string(let rule):
            guard case .string(let text) = value else {
                return site.problem(.wrongKind, "Expected \(rule.explanation), found \(describe(value)).")
            }
            return check(text, rule, site.pointer, site.file)
        case .choice(let choices):
            guard case .string(let text) = value, choices.contains(text) else {
                return site.problem(.notOneOf, "Expected one of: \(choices.joined(separator: ", ")).")
            }
        case .constant(let expected):
            guard case .string(expected) = value else { return site.problem(.notOneOf, "Expected \"\(expected)\".") }
        default:
            guard case .null = value else {
                return site.problem(.wrongKind, "Expected null, found \(describe(value)).")
            }
        }
        return []
    }

    private static func integerProblems(
        _ value: JSONValue,
        _ minimum: Int?,
        _ maximum: Int?,
        _ site: Site
    ) -> [Diagnostic] {
        guard case .number(let number) = value, number.rounded() == number,
            Swift.abs(number) <= 9_007_199_254_740_992
        else {
            return site.problem(.wrongKind, "Expected a whole number, found \(describe(value)).")
        }
        if let minimum, number < Double(minimum) {
            return site.problem(.outOfRange, "The number is at least \(minimum).")
        }
        if let maximum, number > Double(maximum) {
            return site.problem(.outOfRange, "The number is at most \(maximum).")
        }
        return []
    }

    private static func numberProblems(
        _ value: JSONValue,
        _ minimum: Double?,
        _ maximum: Double?,
        exclusive: Bool,
        _ site: Site
    ) -> [Diagnostic] {
        guard case .number(let number) = value else {
            return site.problem(.wrongKind, "Expected a number, found \(describe(value)).")
        }
        if let minimum, exclusive ? number <= minimum : number < minimum {
            return site.problem(.outOfRange, "The number is \(exclusive ? "above" : "at least") \(minimum).")
        }
        if let maximum, number > maximum { return site.problem(.outOfRange, "The number is at most \(maximum).") }
        return []
    }

    private static func arrayProblems(
        _ value: JSONValue,
        of element: Shape,
        _ counts: ClosedRange<Int>,
        isUnique: Bool,
        _ site: Site
    ) -> [Diagnostic] {
        guard case .array(let elements) = value else {
            return site.problem(.wrongKind, "Expected an array, found \(describe(value)).")
        }
        if elements.count < counts.lowerBound {
            return site.problem(.outOfRange, "The array has at least \(counts.lowerBound) elements.")
        }
        if elements.count > counts.upperBound {
            return site.problem(.outOfRange, "The array has at most \(counts.upperBound) elements.")
        }
        if isUnique, Set(elements).count != elements.count {
            return site.problem(.invalidFormat, "The array repeats an element; each must be different.")
        }
        return elements.enumerated().flatMap {
            problems($0.element, element, site.pointer.appending($0.offset), site.file)
        }
    }

    private static func mapProblems(
        _ value: JSONValue,
        keys: StringRule,
        values: Shape,
        _ counts: ClosedRange<Int>,
        _ site: Site
    ) -> [Diagnostic] {
        guard case .object(let members) = value else {
            return site.problem(.wrongKind, "Expected an object, found \(describe(value)).")
        }
        if members.count < counts.lowerBound {
            return site.problem(.outOfRange, "The object has at least \(counts.lowerBound) keys.")
        }
        if members.count > counts.upperBound {
            return site.problem(.outOfRange, "The object has at most \(counts.upperBound) keys.")
        }
        return members.sorted { $0.key < $1.key }.flatMap { name, member in
            let memberPointer = site.pointer.appending(name)
            guard keys.matches(name), fitsLength(name, keys) else {
                return site.problem(.invalidFormat, "The key isn't \(keys.explanation).", at: memberPointer)
            }
            return problems(member, values, memberPointer, site.file)
        }
    }

    private static func taggedProblems(_ value: JSONValue, _ tagged: TaggedShape, _ site: Site) -> [Diagnostic] {
        guard case .object(let members) = value else {
            return site.problem(.wrongKind, "Expected an object, found \(describe(value)).")
        }
        guard case .string(let tag)? = members[tagged.tag] else {
            return site.problem(.missingKey, "The object needs \"\(tagged.tag)\".")
        }
        if let match = tagged.cases.first(where: { $0.value == tag }) {
            return check(members, match.shape, site.pointer, site.file)
        }
        if let otherwise = tagged.otherwise, otherwise.rule.matches(tag) {
            return check(members, otherwise.shape, site.pointer, site.file)
        }
        // A near miss of a listed value, such as state.sett, names the value it most likely meant.
        let values = tagged.cases.map(\.value)
        let candidates = Diagnostic.candidates(for: tag, among: values)
        var message = "\"\(tagged.tag)\" is one of \(values.joined(separator: ", "))"
        message += tagged.otherwise.map { ", or \($0.rule.explanation)." } ?? "."
        if let nearest = candidates.first, Diagnostic.isNearMiss(nearest, of: tag) {
            message += " Did you mean \(nearest)?"
        }
        let pointer = site.pointer.appending(tagged.tag)
        return [Diagnostic(.notOneOf, file: site.file, at: pointer, message, candidates: candidates)]
    }

    private static func check(
        _ text: String,
        _ rule: StringRule,
        _ pointer: JSONPointer,
        _ file: String
    ) -> [Diagnostic] {
        let length = text.unicodeScalars.count
        if let minimum = rule.minimumLength, length < minimum {
            return [Diagnostic(.outOfRange, file: file, at: pointer, "The string has at least \(minimum) characters.")]
        }
        if let maximum = rule.maximumLength, length > maximum {
            return [Diagnostic(.outOfRange, file: file, at: pointer, "The string has at most \(maximum) characters.")]
        }
        guard rule.matches(text) else {
            return [Diagnostic(.invalidFormat, file: file, at: pointer, "Expected \(rule.explanation).")]
        }
        return []
    }

    private static func fitsLength(_ text: String, _ rule: StringRule) -> Bool {
        let length = text.unicodeScalars.count
        return length >= (rule.minimumLength ?? 0) && length <= (rule.maximumLength ?? .max)
    }

    private static func check(
        _ members: [String: JSONValue],
        _ object: ObjectShape,
        _ pointer: JSONPointer,
        _ file: String
    ) -> [Diagnostic] {
        var found: [Diagnostic] = []
        for (name, member) in members.sorted(by: { $0.key < $1.key }) {
            let memberPointer = pointer.appending(name)
            if name == ObjectShape.commentKey {
                found += problems(member, .string(Grammar.comment), memberPointer, file)
            } else if let field = object.field(named: name) {
                found += problems(member, field.shape, memberPointer, file)
            } else {
                let known = object.fields.map(\.name).joined(separator: ", ")
                found.append(Diagnostic(
                    .unknownKey, file: file, at: memberPointer,
                    "This key isn't allowed here. The keys are: \(known.isEmpty ? "none" : known)."
                ))
            }
        }
        for field in object.fields where field.isRequired && members[field.name] == nil {
            found.append(Diagnostic(.missingKey, file: file, at: pointer, "The object needs \"\(field.name)\"."))
        }
        if !object.exactlyOne.isEmpty {
            let present = object.exactlyOne.filter { group in group.contains { members[$0] != nil } }
            let complete = present.filter { group in group.allSatisfy { members[$0] != nil } }
            if present.count != 1 || complete.count != 1 {
                let groups = object.exactlyOne.map { $0.joined(separator: " with ") }.joined(separator: ", or ")
                found.append(
                    Diagnostic(.notOneOf, file: file, at: pointer, "The object needs exactly one of: \(groups).")
                )
            }
        }
        return found
    }

    private static func checkOneOf(
        _ value: JSONValue,
        _ alternatives: [Shape],
        _ pointer: JSONPointer,
        _ file: String
    ) -> [Diagnostic] {
        var candidates: [(shape: Shape, problems: [Diagnostic])] = []
        for alternative in alternatives {
            let found = problems(value, alternative, pointer, file)
            if found.isEmpty { return [] }
            candidates.append((alternative, found))
        }
        // Report the alternative the value was most likely meant as: an object with the alternative's required keys,
        // or the alternative of the same JSON kind.
        if case .object(let members) = value, let meant = candidates.first(where: {
            requiredKeys(of: $0.shape).map { $0.allSatisfy { members[$0] != nil } && !$0.isEmpty } ?? false
        }) {
            return meant.problems
        }
        if let sameKind = candidates.first(where: {
            kind(of: $0.shape) == kind(of: value) && kind(of: value) != "object"
        }) {
            return sameKind.problems
        }
        let forms = alternatives.map(describe).joined(separator: ", or ")
        return [Diagnostic(.notOneOf, file: file, at: pointer, "Expected \(forms); found \(describe(value)).")]
    }
}

// MARK: Descriptions

extension ShapeChecker {
    private static func resolve(_ shape: Shape) -> Shape {
        if case .reference(let name) = shape, let resolved = Grammar.definitions[name] { return resolve(resolved) }
        return shape
    }

    private static func requiredKeys(of shape: Shape) -> [String]? {
        guard case .object(let object) = resolve(shape) else { return nil }
        return object.fields.filter(\.isRequired).map(\.name)
    }

    private static func kind(of shape: Shape) -> String {
        switch resolve(shape) {
        case .boolean: "boolean"
        case .integer, .number: "number"
        case .string, .choice, .constant: "string"
        case .null: "null"
        case .array: "array"
        case .map, .object, .tagged: "object"
        case .oneOf: "any"
        case .reference: "any"
        }
    }

    private static func kind(of value: JSONValue) -> String {
        switch value {
        case .null: "null"
        case .bool: "boolean"
        case .number: "number"
        case .string: "string"
        case .array: "array"
        case .object: "object"
        }
    }

    static func describe(_ value: JSONValue) -> String {
        switch value {
        case .null: "null"
        case .bool: "a Boolean"
        case .number: "a number"
        case .string: "a string"
        case .array: "an array"
        case .object: "an object"
        }
    }

    static func describe(_ shape: Shape) -> String {
        if case .reference(let name) = shape {
            switch name {
            case "formula": return "a formula {\"=\": …}"
            case "words": return "words {\"string\": …}"
            case "verbatim": return "untranslated words {\"verbatim\": …}"
            case "binding": return "a binding {\"bind\": …}"
            case "literal": return "a literal"
            default: break
            }
        }
        switch resolve(shape) {
        case .boolean: return "true or false"
        case .integer: return "a whole number"
        case .number: return "a number"
        case .string(let rule): return rule.explanation
        case .choice(let choices): return "one of \(choices.joined(separator: ", "))"
        case .constant(let text): return "\"\(text)\""
        case .null: return "null"
        case .array: return "an array"
        case .map, .object, .tagged: return "an object"
        case .oneOf(let alternatives): return alternatives.map(describe).joined(separator: ", or ")
        case .reference(let name): return name
        }
    }
}
