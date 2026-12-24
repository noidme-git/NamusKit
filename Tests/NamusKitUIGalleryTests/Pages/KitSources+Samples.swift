import Foundation
import NamusKitUITesting

extension KitSources {
    /// The code each case of the first `switch sample` in `text` runs, by the case's name: the case's own lines, then
    /// the lines of each helper declared in the same file that it calls, and of the helpers those call, once each;
    /// string literals and comments left out (see ``code(of:)``). A helper is a function, a computed property or a type
    /// declared with a body, other than `body`, which holds the switch itself. A switch nested in a case is part of
    /// that case's code, and its cases are no samples of their own.
    ///
    /// Each samples' view of the gallery draws its samples in such a switch, so this is what a sample shows: the
    /// gallery's levels read its words, and its coverage reads what it applies.
    static func sampleCases(in text: String) -> [String: String] {
        let split = code(of: text).split(separator: "\n", omittingEmptySubsequences: false).map(String.init)
        let lines = joiningCaseNames(split)
        guard let start = lines.firstIndex(where: { $0.contains("switch sample {") }) else { return [:] }
        let helpers = helperCode(in: lines)
        var blocks: [(cases: [String], lines: [String])] = []
        var depth = 0
        for (index, line) in lines.enumerated().dropFirst(start) {
            if depth == 1, let match = line.firstMatch(of: /^\s*case\s+(\.\w+(?:\s*,\s*\.\w+)*)\s*:(.*)$/) {
                let cases = match.output.1.split(separator: ",").map {
                    String($0.trimmingCharacters(in: .whitespaces).dropFirst())
                }
                blocks.append((cases, [String(match.output.2)]))
            } else if depth >= 1, !blocks.isEmpty {
                blocks[blocks.count - 1].lines.append(line)
            }
            depth += line.count { $0 == "{" } - line.count { $0 == "}" }
            if depth <= 0, index > start {
                break
            }
        }
        var cases: [String: String] = [:]
        for block in blocks {
            let code = withHelpers(block.lines.joined(separator: "\n"), from: helpers)
            for name in block.cases {
                cases[name] = code
            }
        }
        return cases
    }

    /// `lines`, each case whose names run over lines, as `case .open, .countered,` above `.expired:`, joined onto its
    /// first line, so a case is read with all its names however it is wrapped.
    private static func joiningCaseNames(_ lines: [String]) -> [String] {
        var joined: [String] = []
        for line in lines {
            if let last = joined.last, last.wholeMatch(of: /\s*case\s+\.\w+(?:\s*,\s*\.\w+)*\s*,\s*/) != nil {
                joined[joined.count - 1] = "\(last) \(line.trimmingCharacters(in: .whitespaces))"
            } else {
                joined.append(line)
            }
        }
        return joined
    }

    /// The text of each samples' view among `files`, by its path, such as "Pages/DisplaySamples.swift", followed by
    /// the text of its extensions beside it, `<Group>Samples+<Part>.swift`, in the order of their names: what
    /// ``sampleCases(in:)`` reads, so a case's helpers may sit in an extension that keeps a long samples' view short.
    /// A view's own `switch sample` comes first, and an extension holds none.
    static func samplesViews(in files: [File]) -> [String: String] {
        var views: [String: String] = [:]
        for file in files where file.path.hasSuffix("Samples.swift") {
            let stem = file.path.dropLast(".swift".count)
            let extensions = files.filter { other in
                guard other.path.hasPrefix("\(stem)+"), other.path.hasSuffix(".swift") else { return false }
                return !other.path.dropFirst(stem.count).contains("/")
            }
            views[file.path] = ([file] + extensions.sorted { $0.path < $1.path }).map(\.text).joined(separator: "\n")
        }
        return views
    }

    /// `code`, then the code of each helper among `helpers` that it names, and of each helper those name, once each.
    private static func withHelpers(_ code: String, from helpers: [String: String]) -> String {
        var pieces = [code]
        var included: Set<String> = []
        var pending = Array(words(in: code))
        while let word = pending.popLast() {
            guard let helper = helpers[word], included.insert(word).inserted else { continue }
            pieces.append(helper)
            pending.append(contentsOf: words(in: helper))
        }
        return pieces.joined(separator: "\n")
    }

    /// The code of each function, computed property and type `lines` declares with a body, by its name, overloads one
    /// after the other; all but `body`, which holds the switch itself.
    private static func helperCode(in lines: [String]) -> [String: String] {
        let declaration = /\b(?:func|var|struct|enum|class)\s+(\w+)[^{]*\{/
        var helpers: [String: String] = [:]
        for (index, line) in lines.enumerated() {
            guard let match = line.firstMatch(of: declaration), match.output.1 != "body" else { continue }
            var depth = 0
            var block: [String] = []
            for inner in lines[index...] {
                block.append(inner)
                depth += inner.count { $0 == "{" } - inner.count { $0 == "}" }
                if depth <= 0 {
                    break
                }
            }
            let name = String(match.output.1)
            let code = block.joined(separator: "\n")
            helpers[name] = helpers[name].map { "\($0)\n\(code)" } ?? code
        }
        return helpers
    }
}
