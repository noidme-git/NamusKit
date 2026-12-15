import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting

/// The work the example apps take, against the limits that bound it: the table the baseline test checks the examples
/// against, committed beside it as `WorkBaseline.json`.
///
/// Each count comes from the part that owns it. Drawing every screen under every setting its golden draws it under
/// counts the nodes drawn, the rows of each list and each formula's steps (``RenderTree``). Lowering each of the
/// language's bounds on a copy, as an app may, finds the least the checker accepts an example at, which is the most the
/// example takes of it (``LoweredBounds``). Walking the action lists as the runner runs them finds the longest run and
/// the deepest chain of named lists (``RunWalk``), and the renderer's tests drive that run through the runner at those
/// counts and one below them. Counts only, never times: every run on every Mac measures the same.
struct WorkBaseline: Codable, Equatable {
    /// What one example takes.
    struct Example: Codable, Equatable {
        /// The most of each bound the example takes, by the bound's name.
        var limits: [String: Int]
        /// The work drawing each screen takes: the most of each count under any setting its golden draws it under.
        var screens: [String: RenderTree.Work]
    }

    /// One bound: the most any example takes of it, its standard value, and what that leaves.
    struct Row: Codable, Equatable {
        var measured: Int
        var limit: Int
        var headroom: Int
    }

    /// Each example's work, by name.
    var examples: [String: Example]
    /// Each bound measured, by name.
    var limits: [String: Row]

    /// Every example, measured.
    @MainActor
    static func measure() async throws -> WorkBaseline {
        var examples: [String: Example] = [:]
        for name in ExampleProjects.names {
            examples[name] = try await measure(name)
        }
        var limits: [String: Row] = [:]
        for bound in MeasuredBound.all {
            let measured = examples.values.compactMap { $0.limits[bound.name] }.max() ?? 0
            limits[bound.name] = Row(measured: measured, limit: bound.standard, headroom: bound.standard - measured)
        }
        return WorkBaseline(examples: examples, limits: limits)
    }

    /// The example `name`, measured: each of its screens drawn under every setting, its definition checked with each
    /// bound lowered, and its action lists walked.
    @MainActor
    static func measure(_ name: String) async throws -> Example {
        let tree = try await ExampleRun.tree(of: name)
        var screens: [String: RenderTree.Work] = [:]
        for screen in ExampleScreen.all where screen.example == name {
            for settings in ExampleScreen.settings {
                let work = await tree.work(
                    of: screen.screen,
                    arguments: screen.arguments,
                    sensitiveArguments: screen.sensitiveArguments,
                    settings: settings
                )
                screens[screen.screen.rawValue] = screens[screen.screen.rawValue, default: RenderTree.Work()].most(work)
            }
        }
        var limits = try LoweredBounds.measure(name)
        let runs = RunWalk(app: try await ExampleRun.app(name)).worst
        limits["runDepth"] = runs.depth
        limits["actionsPerRun"] = runs.actions
        limits["formulaSteps"] = screens.values.map(\.mostSteps).max() ?? 0
        limits["rowsPerList"] = screens.values.map(\.mostRows).max() ?? 0
        return Example(limits: limits, screens: screens)
    }

    /// The table as it's committed: keys sorted, indented, and ending in a line break, so the same counts always
    /// write the same bytes.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self) + Data("\n".utf8)
    }
}

/// A bound the baseline measures: its name, its standard value, and the file whose doc comment cites what was
/// measured.
struct MeasuredBound: Sendable {
    let name: String
    let standard: Int
    /// The file that declares the bound, from the package's root.
    let file: String

    static let language = "Sources/NamusKitLanguage/Atoms/Limits.swift"
    static let renderer = "Sources/NamusKitRenderer/Atoms/RendererLimits.swift"

    /// Every bound measured: the language's on what one evaluation takes and what a definition says, and the
    /// renderer's on what a run does and how many rows a list draws.
    static let all = [
        MeasuredBound(name: "formulaSteps", standard: Limits.standard.formulaSteps, file: language),
        MeasuredBound(name: "formulaNodes", standard: Limits.standard.formulaNodes, file: language),
        MeasuredBound(name: "formulaDepth", standard: Limits.standard.formulaDepth, file: language),
        MeasuredBound(name: "nodesPerScreen", standard: Limits.standard.nodesPerScreen, file: language),
        MeasuredBound(name: "nodesPerApp", standard: Limits.standard.nodesPerApp, file: language),
        MeasuredBound(name: "children", standard: Limits.standard.children, file: language),
        MeasuredBound(name: "fragmentDepth", standard: Limits.standard.fragmentDepth, file: language),
        MeasuredBound(name: "jsonDepth", standard: Limits.standard.jsonDepth, file: language),
        MeasuredBound(name: "actionsPerList", standard: Limits.standard.actionsPerList, file: language),
        MeasuredBound(name: "actionDepth", standard: Limits.standard.actionDepth, file: language),
        MeasuredBound(name: "runDepth", standard: RendererLimits.standard.runDepth, file: renderer),
        MeasuredBound(name: "actionsPerRun", standard: RendererLimits.standard.actionsPerRun, file: renderer),
        MeasuredBound(name: "rowsPerList", standard: RendererLimits.standard.rowsPerList, file: renderer)
    ]

    /// How the sentence a measured bound's doc comment holds starts.
    static let lead = "Measured: the example apps take at most"

    /// The sentence the doc comment of a bound measured as `row` holds, with its numbers' thousands set apart by
    /// commas, as the docs write them.
    static func sentence(for row: WorkBaseline.Row) -> String {
        let style = IntegerFormatStyle<Int>().locale(Locale(identifier: "en_US"))
        return "\(lead) \(row.measured.formatted(style)), which leaves \(row.headroom.formatted(style))."
    }

    /// The doc comment of `name`'s declaration in `source`, its lines joined by spaces; empty when it has none.
    static func comment(of name: String, in source: String) -> String {
        let lines = source.components(separatedBy: "\n")
        guard let declaration = lines.firstIndex(where: { $0.contains("public var \(name) =") }) else { return "" }
        var comment: [String] = []
        for line in lines[..<declaration].reversed() {
            let text = line.trimmingCharacters(in: .whitespaces)
            guard text.hasPrefix("///") else { break }
            comment.insert(String(text.dropFirst(3)).trimmingCharacters(in: .whitespaces), at: 0)
        }
        return comment.joined(separator: " ")
    }
}
