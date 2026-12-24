import Foundation
import NamusKitUITesting

/// Which of the kit's public components use which of its components and internal parts, read from its sources, so
/// each "Used by" line can be checked against the components that use it.
///
/// A component uses another where its code names it: a type by its name, a modifier by a call on a view, a style by its
/// shorthand, as `.buttonStyle(.primary)` names ``PrimaryButtonStyle``; directly, or through the kit's internal types
/// and modifiers, but never through another public component. A word in a string or a comment, a preview, or a type
/// nested in a component, such as `Avatar.Size`, doesn't use it.
struct ComponentUses {
    /// The folders whose code uses components: the pages only show them.
    static let levelFolders = ["Atoms/", "Molecules/", "Organisms/", "Templates/"]

    /// The public components each public component is used by, by name: a type's, or a modifier's.
    let users: [String: Set<String>]

    /// What each public component's code reaches: the components and the kit's internal types and modifiers it uses,
    /// and what those internal ones use in turn, but not what another public component uses.
    private let reached: [String: Set<String>]

    /// The uses, in `files`, of `components`, the public components' names.
    init(files: [KitSources.File], components: Set<String>) {
        let files = files.filter { file in Self.levelFolders.contains(where: file.path.hasPrefix) }
        let blocks = files.flatMap { SourceBlock.blocks(in: KitSources.code(of: $0.text)) }
        var styles: [String: String] = [:]
        for shorthand in files.flatMap({ KitSources.styleShorthands(in: $0.text) }) {
            styles["\(shorthand.modifier).\(shorthand.shorthand)"] = shorthand.style
        }
        let types = components.union(blocks.filter { $0.kind == .type && !$0.isPublic }.map(\.owner))
        let modifiers = Dictionary(grouping: blocks.filter { $0.kind == .modifier }, by: \.owner)
            .mapValues { Set($0.map(\.extendedType)) }
        var edges: [String: Set<String>] = [:]
        for block in blocks {
            edges[block.owner, default: []].formUnion(block.uses(types: types, modifiers: modifiers, styles: styles))
        }
        var reached: [String: Set<String>] = [:]
        var users: [String: Set<String>] = [:]
        for user in components {
            var seen: Set<String> = []
            var pending = Array(edges[user] ?? [])
            while let next = pending.popLast() {
                guard seen.insert(next).inserted else { continue }
                if components.contains(next) {
                    if next != user {
                        users[next, default: []].insert(user)
                    }
                } else {
                    pending.append(contentsOf: edges[next] ?? [])
                }
            }
            reached[user] = seen
        }
        self.reached = reached
        self.users = users
    }

    /// The public components that use `part`, one of the kit's internal types or modifiers, by name: directly, or
    /// through its other internal types and modifiers, but never through another public component.
    func users(ofInternal part: String) -> Set<String> {
        Set(reached.filter { $0.value.contains(part) }.keys)
    }
}

/// A top-level declaration's code in the kit's sources: a type's, a modifier's, or another member of an extension,
/// which is part of the type it extends.
struct SourceBlock {
    /// What a block declares.
    enum Kind {
        case type, modifier, member
    }

    let kind: Kind
    /// The type or modifier it declares or is part of.
    let owner: String
    /// Whether it's declared public.
    let isPublic: Bool
    /// Its code, with strings emptied and comments left out.
    let code: String
    /// The type a modifier's extension extends: `View` for one every view takes, else the type whose method it is.
    var extendedType = "View"

    /// The types among `types` and the modifiers among `modifiers`, each with the types its extensions extend, its
    /// code uses, and the styles it names by their shorthands in `styles`, keyed "modifier.shorthand". A modifier
    /// another type's extension declares is that type's method, so code that never names the type calls another
    /// method of the same name, as an avatar's `photo(_:)` isn't a suggestion row's.
    func uses(types: Set<String>, modifiers: [String: Set<String>], styles: [String: String]) -> Set<String> {
        var uses: Set<String> = []
        let generics = Self.genericParameters(in: code)
        let words = Set(code.matches(of: /[A-Za-z_]\w*/).map { String($0.output) })
        func calls(_ modifier: String) -> Bool {
            guard let extended = modifiers[modifier] else { return false }
            return extended.contains("View") || !extended.isDisjoint(with: words)
        }
        for match in code.matches(of: /[A-Za-z_]\w*/) {
            let word = String(match.output)
            guard word.first?.isUppercase == true, types.contains(word), !generics.contains(word),
                  !Self.isNested(code[match.range.upperBound...]),
                  !Self.isMember(code[..<match.range.lowerBound]) else { continue }
            uses.insert(word)
        }
        for match in code.matches(of: /\.\s*([a-z]\w*)\s*\(/) {
            let name = String(match.output.1)
            let before = code[..<match.range.lowerBound]
            let receiver = Self.receiver(of: before)
            if calls(name), receiver?.first?.isUppercase != true, !Self.isImplicitMember(before) {
                uses.insert(name)
            }
        }
        if kind == .modifier {
            // Inside a modifier, another is called on the view it modifies without a dot.
            for match in code.matches(of: /(?:^|[\s({,])([a-z]\w*)\(/) where match.output.1 != owner {
                let name = String(match.output.1)
                if calls(name) {
                    uses.insert(name)
                }
            }
        }
        for match in code.matches(of: /\.([a-z]\w*)\(\s*\.([a-z]\w*)/) {
            if let style = styles["\(match.output.1).\(match.output.2)"] {
                uses.insert(style)
            }
        }
        return uses
    }

    /// The names the code's declarations give their generic parameters, `Composer` in `Screen<Composer: View>`: in the
    /// code, each names its parameter, never the component of the same name.
    private static func genericParameters(in code: String) -> Set<String> {
        var names: Set<String> = []
        for match in code.matches(of: /(?:struct|enum|class|actor|func)\s+\w+\s*</) {
            var depth = 1
            var parameters = [""]
            for character in code[match.range.upperBound...] {
                if character == "<" {
                    depth += 1
                } else if character == ">" {
                    depth -= 1
                    if depth == 0 { break }
                } else if character == ",", depth == 1 {
                    parameters.append("")
                    continue
                }
                parameters[parameters.count - 1].append(character)
            }
            for parameter in parameters {
                if let name = parameter.firstMatch(of: /^\s*([A-Za-z_]\w*)/) {
                    names.insert(String(name.output.1))
                }
            }
        }
        return names
    }

    /// Whether a dot starts a member with nothing before it to call it on, as an enum's case does in a pattern,
    /// `case .concealed(let preview):`, or as a value, `return .concealed(preview: nil)` or `[.concealed(id: "2")]`:
    /// the code before it, past any space, ends at a keyword, or at a mark that opens, separates or compares, never at
    /// a view's name or the bracket that closes one. A ternary's question mark has a space before the dot, unlike
    /// optional chaining's.
    private static func isImplicitMember(_ before: Substring) -> Bool {
        let trimmed = before.reversed().drop(while: \.isWhitespace)
        guard let last = trimmed.first else { return true }
        if last.isLetter || last.isNumber || last == "_" {
            let word = String(trimmed.prefix { $0.isLetter || $0.isNumber || $0 == "_" }.reversed())
            return expressionKeywords.contains(word)
        }
        if last == "?" || last == "!" {
            return before.last?.isWhitespace == true
        }
        return !")]}\">".contains(last)
    }

    /// The keywords an expression or a pattern follows, so a dot after one starts it.
    private static let expressionKeywords: Set = [
        "as", "await", "case", "else", "guard", "if", "in", "is", "let", "repeat", "return", "switch", "throw", "try",
        "var", "where", "while", "yield"
    ]

    /// Whether the code after a type's name goes on to a type nested in it, as `.Size` after `Avatar`.
    private static func isNested(_ after: Substring) -> Bool {
        let rest = after.drop(while: \.isWhitespace)
        return rest.first == "." && rest.dropFirst().drop(while: \.isWhitespace).first?.isUppercase == true
    }

    /// Whether the code before a name makes it a member of something else, as `Size` in `Avatar.Size`.
    private static func isMember(_ before: Substring) -> Bool {
        before.reversed().drop(while: \.isWhitespace).first == "."
    }

    /// The name a call's dot follows, `Self` in `Self.tap(…)`; nil where an expression, such as a view built on the
    /// line above, does.
    private static func receiver(of before: Substring) -> Substring? {
        let trimmed = before.reversed().drop(while: \.isWhitespace)
        let name = trimmed.prefix { $0.isLetter || $0.isNumber || $0 == "_" }
        return name.isEmpty ? nil : Substring(name.reversed())
    }

    /// The blocks of a file's `code`: each top-level type, each modifier, and each other member of an extension, as
    /// part of the type it extends; previews, and the extensions that declare a style's shorthands, left out.
    static func blocks(in code: String) -> [SourceBlock] {
        let lines = code.split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let type = /^(public )?(?:\w+ )*?(?:struct|enum|class|actor|protocol) (\w+)/
        var blocks: [SourceBlock] = []
        var index = 0
        while index < lines.count {
            let line = lines[index].replacing(/^(?:@\w+(?:\([^)]*\))?\s+)+/, with: "")
            let isDeclaration = line.first?.isLetter == true || line.hasPrefix("#Preview")
            let end = isDeclaration ? Self.end(of: index, in: lines) : index
            defer { index = end + 1 }
            if let match = line.firstMatch(of: type) {
                blocks.append(SourceBlock(
                    kind: .type,
                    owner: String(match.output.2),
                    isPublic: match.output.1 != nil,
                    code: lines[index...end].joined(separator: "\n")
                ))
            } else if let match = line.firstMatch(of: /^(?:public |private |fileprivate )?extension (\w+)/),
                      !line.contains(" where Self == "), end > index {
                blocks += members(of: String(match.output.1), in: Array(lines[(index + 1)..<end]))
            }
        }
        return blocks
    }

    /// The last line of the declaration starting at `start`: where its braces close, or the line before the next
    /// declaration where it has none, as an import. A `where` clause on a line of its own is part of the declaration,
    /// as is the `>` that closes generic parameters written over several lines.
    static func end(of start: Int, in lines: [String]) -> Int {
        var depth = 0
        var opened = false
        for index in start..<lines.count {
            let line = lines[index]
            if !opened, index > start, let first = line.first, !first.isWhitespace, first != "{",
               !line.hasPrefix("where "), !line.hasPrefix(">") {
                return index - 1
            }
            depth += line.count { $0 == "{" } - line.count { $0 == "}" }
            opened = opened || line.contains("{")
            if opened, depth <= 0 {
                return index
            }
        }
        return lines.count - 1
    }

    /// The members of an extension of `type` whose body is `lines`: a modifier for each function an `extension View`
    /// declares, and for each public one returning a view that another extension declares; each other member part of
    /// `type`. A member starts at a line of the extension's own indent that starts a declaration, with a word, an
    /// attribute or a directive, so the line that closes parameters written over several lines stays in its function.
    static func members(of type: String, in lines: [String]) -> [SourceBlock] {
        var members: [[String]] = []
        var depth = 0
        for line in lines {
            let first = line.hasPrefix("    ") ? line.dropFirst(4).first : nil
            let startsMember = depth == 0 && (first?.isLetter == true || first == "@" || first == "#")
            let followsAttribute = members.last?.last?.wholeMatch(of: /\s*@\w+(?:\(.*\))?/) != nil
            if startsMember, !followsAttribute {
                members.append([line])
            } else if !members.isEmpty {
                members[members.count - 1].append(line)
            }
            depth += line.count { $0 == "{" } - line.count { $0 == "}" }
        }
        let function = /^\s*(?:@\w+(?:\([^)]*\))?\s+)*(public )?(?:\w+ )*?func (\w+)/
        return members.map { member in
            let code = member.joined(separator: "\n")
            let signature = code.prefix { $0 != "{" }
            guard let match = code.firstMatch(of: function), !signature.contains("static "),
                  type == "View" || (match.output.1 != nil && signature.contains("some View")) else {
                return SourceBlock(kind: .member, owner: type, isPublic: false, code: code)
            }
            let isPublic = match.output.1 != nil
            return SourceBlock(
                kind: .modifier,
                owner: String(match.output.2),
                isPublic: isPublic,
                code: code,
                extendedType: type
            )
        }
    }
}
