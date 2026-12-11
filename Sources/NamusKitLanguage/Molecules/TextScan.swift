import Foundation
import NamusKitWire

/// The first pass over a parsed file, before its shape is checked: how deeply it nests, and every key and string in
/// it, for characters no definition may hold and for text that looks like a secret.
///
/// Control characters go first because other checks can be fooled by them: a URL parser that strips a tab can let
/// `/\t/evil.example` pass a same-origin check. So every C0 and C1 control character, DEL, and every bidi override or
/// isolate is refused anywhere in a definition, in keys as well as values.
struct TextScan {
    let file: String
    let limits: Limits
    /// Whether to look for secrets: definitions yes, the lock (all hashes) no.
    let looksForSecrets: Bool
    private(set) var diagnostics: [Diagnostic] = []

    init(file: String, limits: Limits, looksForSecrets: Bool) {
        self.file = file
        self.limits = limits
        self.looksForSecrets = looksForSecrets
    }

    /// Scans `value`; returns false when it nests too deeply to check further.
    mutating func scan(_ value: JSONValue) -> Bool {
        scan(value, at: .root, depth: 0, key: nil)
    }

    private mutating func scan(_ value: JSONValue, at pointer: JSONPointer, depth: Int, key: String?) -> Bool {
        switch value {
        case .string(let text):
            check(text, at: pointer, key: key)
        case .array(let elements):
            guard depth < limits.jsonDepth else { return tooDeep(at: pointer) }
            for (index, element) in elements.enumerated()
            where !scan(element, at: pointer.appending(index), depth: depth + 1, key: key) {
                return false
            }
        case .object(let members):
            guard depth < limits.jsonDepth else { return tooDeep(at: pointer) }
            for (name, member) in members.sorted(by: { $0.key < $1.key }) {
                let memberPointer = pointer.appending(name)
                if let position = Self.forbiddenPosition(in: name) {
                    diagnostics.append(Diagnostic(
                        .forbiddenCharacter, file: file, at: memberPointer,
                        "A key holds a control character or a bidi override at character \(position + 1). Remove it."
                    ))
                }
                guard scan(member, at: memberPointer, depth: depth + 1, key: name) else { return false }
            }
        case .null, .bool, .number:
            break
        }
        return true
    }

    private mutating func tooDeep(at pointer: JSONPointer) -> Bool {
        diagnostics.append(Diagnostic(
            .tooDeep, file: file, at: pointer,
            "Arrays and objects nest at most \(limits.jsonDepth) deep in a definition. Use a fragment for deep trees."
        ))
        return false
    }

    private mutating func check(_ text: String, at pointer: JSONPointer, key: String?) {
        if let position = Self.forbiddenPosition(in: text) {
            diagnostics.append(Diagnostic(
                .forbiddenCharacter, file: file, at: pointer,
                "The string holds a control character or a bidi override at character \(position + 1). Remove it."
            ))
            return
        }
        guard looksForSecrets, key != "signedBy", Self.looksLikeSecret(text) else { return }
        diagnostics.append(Diagnostic(
            .looksLikeSecret, file: file, at: pointer,
            "The string looks like a secret. Credentials never live in a definition: name a credential on the "
                + "backend and let the app's Swift supply it."
        ))
    }

    // MARK: Rules

    /// Where the first character no definition may hold is, counted in Unicode scalars; nil when there's none.
    static func forbiddenPosition(in text: String) -> Int? {
        text.unicodeScalars.firstIndex(where: isForbidden).map {
            text.unicodeScalars.distance(from: text.unicodeScalars.startIndex, to: $0)
        }
    }

    /// C0 and C1 control characters, DEL, and the bidi embeddings, overrides, isolates and marks.
    static func isForbidden(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x00...0x1F, 0x7F...0x9F: true
        case 0x200E, 0x200F, 0x061C: true
        case 0x202A...0x202E, 0x2066...0x2069: true
        default: false
        }
    }

    /// Prefixes well-known credentials begin with.
    static let secretPrefixes = [
        "sk_live_", "sk_test_", "rk_live_", "ghp_", "gho_", "ghs_", "ghu_", "github_pat_", "glpat-", "xoxb-", "xoxp-",
        "xoxa-", "AKIA", "ASIA", "AIza", "sk-"
    ]

    /// Whether `text` looks like a secret: a bearer credential, a PEM block, a JSON Web Token, a well-known key
    /// prefix, or a long token of high entropy.
    static func looksLikeSecret(_ text: String) -> Bool {
        let lowered = text.lowercased()
        if lowered.contains("bearer ") { return true }
        if text.contains("-----BEGIN") || text.contains("PRIVATE KEY") { return true }
        for token in tokens(in: text) {
            if token.hasPrefix("eyJ") && token.split(separator: ".").count == 3 && token.count > 30 { return true }
            if token.count >= 16, secretPrefixes.contains(where: { token.hasPrefix($0) }) { return true }
            if token.count >= 32, isHighEntropy(token) { return true }
        }
        return false
    }

    /// The runs of characters a token could be made of.
    private static func tokens(in text: String) -> [Substring] {
        text.split { character in
            !(character.isASCII && (character.isLetter || character.isNumber || "+/=_-.".contains(character)))
        }
    }

    /// Whether a run holds letters of both cases and digits, spread with at least 4 bits of entropy a character, as
    /// random keys do and words, names and paths don't.
    private static func isHighEntropy(_ token: Substring) -> Bool {
        let characters = token.filter { $0 != "." }
        guard characters.count >= 32,
              characters.contains(where: \.isUppercase),
              characters.contains(where: \.isLowercase),
              characters.contains(where: \.isNumber) else { return false }
        var counts: [Character: Int] = [:]
        for character in characters { counts[character, default: 0] += 1 }
        let length = Double(characters.count)
        let entropy = counts.values.reduce(0.0) { total, count in
            let share = Double(count) / length
            return total - share * log2(share)
        }
        return entropy >= 4.0
    }
}
