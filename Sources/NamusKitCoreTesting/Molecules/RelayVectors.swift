import Foundation

/// The vectors a relay's own tests read, made by the kits' tests: one file for each area of what a kit and a relay
/// must agree on, at `relay-vectors/<area>.json` in the package, holding one case a line.
///
/// A suite named `<Area>VectorTests`, in the test target of the kit that owns the area, makes each case's `expect` with
/// the kit's own code and checks the cases against the committed file:
///
/// ```swift
/// @Test func theFoldAreaIsWhatTheKitMakes() throws {
///     let cases = samples.map { sample in
///         RelayVectors.Case(sample.name, input: ["text": sample.text], expect: ["folded": fold(sample.text)])
///     }
///     try RelayVectors.check(area: "fold", cases)
/// }
/// ```
///
/// A run only compares: it fails when the file is missing or a case differs, naming the cases, so the committed files
/// can't drift from what the kits make. A run with `NAMUSKIT_WRITE_RELAY_VECTORS=1` in its environment writes the file
/// instead; `Tools/relay-vectors/run.sh` runs every vector suite that way, then rewrites the files' manifest.
///
/// Each line is `{"expect":…,"input":…,"name":…,"v":1}`, encoded by `JSONEncoder` with its keys sorted, so a file
/// changes only when a case does. The file is found from the suite's own source file, by walking up to the nearest
/// folder that holds a `Package.swift`, so no path names one machine.
public enum RelayVectors {
    /// One case of an area: its name, unique in the area and in lowercase letters and digits in words joined by
    /// hyphens, what goes in, and what the kit makes of it.
    public struct Case: Sendable {
        let name: String
        let input: any Encodable & Sendable
        let expect: any Encodable & Sendable

        /// A case named `name` that gives `input` and expects `expect`, each encoded as JSON: usually an object, such
        /// as `["text": "Café"]` or a value type of the suite's own.
        public init(_ name: String, input: some Encodable & Sendable, expect: some Encodable & Sendable) {
            self.name = name
            self.input = input
            self.expect = expect
        }
    }

    /// Why an area's committed file isn't what its suite makes, or the cases can't be checked.
    public enum Failure: Error, Equatable, Sendable, CustomStringConvertible {
        /// The area has no file yet.
        case missing(area: String)
        /// The area's file differs from what its suite makes. `cases` names first the cases whose line differs or is
        /// new, in the suite's order, then those the suite no longer makes; it's empty when every case's line matches
        /// and only the file's layout differs: the order of its cases, or a line that isn't a case, such as a blank
        /// line or a merge's leftovers.
        case changed(area: String, cases: [String])
        /// Two of the suite's cases share `name`.
        case repeatedName(area: String, name: String)
        /// A case's name isn't lowercase letters and digits in words joined by hyphens.
        case invalidName(area: String, name: String)
        /// The area's name isn't lowercase letters and digits in words joined by hyphens, or it's the manifest's.
        case invalidArea(String)
        /// No folder above the suite's source file holds a `Package.swift`.
        case noPackage

        /// What went wrong, and what to run.
        public var description: String {
            switch self {
            case let .missing(area):
                "\(folderName)/\(area).json is missing: run \(tool) to write it, then commit it"
            case let .changed(area, cases):
                "\(folderName)/\(area).json differs from what the kit makes, "
                    + (cases.isEmpty
                        ? "in its layout (the order of its cases, or a line that isn't a case)"
                        : "in \(cases.joined(separator: ", "))")
                    + ": if the change is meant, run \(tool) and commit the files it writes"
            case let .repeatedName(area, name):
                "two cases of \(area) are named \(name): give each case a name of its own"
            case let .invalidName(area, name):
                "\"\(name)\", a case of \(area), isn't a case name: use lowercase letters and digits in words joined "
                    + "by hyphens"
            case let .invalidArea(area):
                "\"\(area)\" isn't an area name: use lowercase letters and digits in words joined by hyphens"
            case .noPackage:
                "no folder above the suite's source file holds a Package.swift, so \(folderName) can't be found"
            }
        }
    }

    /// Checks `cases` against the committed file of `area`, or writes the file when `environment` sets
    /// `NAMUSKIT_WRITE_RELAY_VECTORS` to `1`. A file that already holds the cases is left as it is.
    ///
    /// - Parameters:
    ///   - area: The area's name, such as `fold`: lowercase letters and digits in words joined by hyphens.
    ///   - cases: The area's cases, in the order the file keeps them, each named in lowercase letters and digits in
    ///     words joined by hyphens.
    ///   - environment: Where the write flag is read: the test process's own, by default.
    ///   - filePath: The suite's source file, which the package's root is found above: the caller's, by default.
    /// - Throws: A ``Failure``: the file is missing or differs (in a run that doesn't write), or the area or a case's
    ///   name is unusable, checked before anything is written; or the error that encoding or writing threw.
    public static func check(
        area: String,
        _ cases: [Case],
        environment: [String: String] = ProcessInfo.processInfo.environment,
        filePath: String = #filePath
    ) throws {
        guard isAreaName(area) else { throw Failure.invalidArea(area) }
        let lines = try encoded(cases, area: area)
        let made = Data(lines.map { $0.line + [newline] }.joined())
        let folder = try packageRoot(above: filePath).appending(path: folderName, directoryHint: .isDirectory)
        let file = folder.appending(path: "\(area).json")
        let committed = try? Data(contentsOf: file)
        if committed == made {
            return
        }
        if environment[writeVariable] == "1" {
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            try made.write(to: file, options: .atomic)
            return
        }
        guard let committed else { throw Failure.missing(area: area) }
        throw Failure.changed(area: area, cases: names(differingBetween: lines, and: committed))
    }

    // MARK: Internals

    /// The folder at the package's root that holds the areas' files and their manifest.
    static let folderName = "relay-vectors"
    /// What regenerates the files and the manifest, from the package's root.
    static let tool = "Tools/relay-vectors/run.sh"
    /// The environment variable that lets a run write the files.
    static let writeVariable = "NAMUSKIT_WRITE_RELAY_VECTORS"
    private static let newline = UInt8(ascii: "\n")

    /// Whether `name` is lowercase letters and digits in words joined by hyphens: the rule for areas' and cases' names.
    private static func isHyphenatedWords(_ name: String) -> Bool {
        name.split(separator: "-", omittingEmptySubsequences: false).allSatisfy { word in
            !word.isEmpty && word.unicodeScalars.allSatisfy { ("a"..."z").contains($0) || ("0"..."9").contains($0) }
        }
    }

    /// Whether `area` is hyphenated words and not the manifest's name, which a case-insensitive disk would take for it.
    private static func isAreaName(_ area: String) -> Bool {
        isHyphenatedWords(area) && area != "manifest"
    }

    /// Each case's name and line, refusing a name that isn't hyphenated words or is used twice.
    private static func encoded(_ cases: [Case], area: String) throws -> [(name: String, line: Data)] {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys, .withoutEscapingSlashes]
        var seen = Set<String>()
        return try cases.map { item in
            guard isHyphenatedWords(item.name) else { throw Failure.invalidName(area: area, name: item.name) }
            guard seen.insert(item.name).inserted else { throw Failure.repeatedName(area: area, name: item.name) }
            return (item.name, try encoder.encode(VectorLine(item: item)))
        }
    }

    /// The nearest folder above `filePath` that holds a `Package.swift`.
    private static func packageRoot(above filePath: String) throws -> URL {
        var components = URL(filePath: filePath).standardizedFileURL.pathComponents.dropLast()
        while let first = components.first {
            let path = first + components.dropFirst().joined(separator: "/")
            let folder = URL(filePath: path, directoryHint: .isDirectory)
            let manifest = folder.appending(path: "Package.swift")
            if FileManager.default.fileExists(atPath: manifest.path(percentEncoded: false)) {
                return folder
            }
            components = components.dropLast()
        }
        throw Failure.noPackage
    }

    /// The names of the cases whose line differs between `made` and the `committed` file, or that only one holds.
    private static func names(differingBetween made: [(name: String, line: Data)], and committed: Data) -> [String] {
        let decoder = JSONDecoder()
        var committedLines: [String: Data] = [:]
        for line in committed.split(separator: newline) {
            if let name = try? decoder.decode(VectorLineName.self, from: Data(line)).name {
                committedLines[name] = Data(line)
            }
        }
        let madeNames = Set(made.map(\.name))
        return made.filter { committedLines[$0.name] != $0.line }.map(\.name)
            + committedLines.keys.filter { !madeNames.contains($0) }.sorted()
    }
}

/// One line of an area's file: the format's version, then the case.
private struct VectorLine: Encodable {
    let item: RelayVectors.Case

    enum CodingKeys: String, CodingKey {
        case version = "v", name, input, expect
    }

    func encode(to encoder: any Encoder) throws {
        var container = encoder.container(keyedBy: CodingKeys.self)
        try container.encode(1, forKey: .version)
        try container.encode(item.name, forKey: .name)
        try container.encode(item.input, forKey: .input)
        try container.encode(item.expect, forKey: .expect)
    }
}

/// Only a line's name, to say which cases differ.
private struct VectorLineName: Decodable {
    let name: String
}
