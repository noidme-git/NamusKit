import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting

/// The work the example apps take, against the limits that bound it: the table the baseline test checks the examples
/// against, committed beside it as `WorkBaseline.json`.
///
/// Each count comes from the part that owns it. Drawing every screen under every setting its golden draws it under
/// counts the nodes drawn, the rows of each list and each formula's steps (``RenderTree``), with the sample content's
/// rows and again with one row more in each list, for what each row adds beyond the sample's few. Lowering each of the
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
        /// What one row more in each of a screen's lists adds to drawing it: the most under any setting.
        var rowCosts: [String: RenderTree.Work]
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
    /// The most one row more adds to drawing any example's screen: what a list costs beyond the sample's rows.
    var rowCost: RenderTree.Work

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
        let rowCost = examples.values.flatMap(\.rowCosts.values).reduce(RenderTree.Work()) { $0.most($1) }
        return WorkBaseline(examples: examples, limits: limits, rowCost: rowCost)
    }

    /// The example `name`, measured: each of its screens drawn under every setting, with the sample content and with
    /// one row more in each list, its definition checked with each bound lowered, and its action lists walked.
    @MainActor
    static func measure(_ name: String) async throws -> Example {
        let tree = try await ExampleRun.tree(of: name)
        let longer = try await ExampleRun.tree(of: name, data: ExampleRun.oneRowMore(in: ExampleRun.data))
        var screens: [String: RenderTree.Work] = [:]
        var rowCosts: [String: RenderTree.Work] = [:]
        for screen in ExampleScreen.all where screen.example == name {
            let key = screen.screen.rawValue
            for settings in ExampleScreen.settings {
                let work = await screen.work(in: tree, under: settings)
                let more = await screen.work(in: longer, under: settings)
                screens[key] = screens[key, default: RenderTree.Work()].most(work)
                rowCosts[key] = rowCosts[key, default: RenderTree.Work()].most(more.beyond(work))
            }
        }
        var limits = try LoweredBounds.measure(name)
        let runs = RunWalk(app: try await ExampleRun.app(name)).worst
        limits["runDepth"] = runs.depth
        limits["actionsPerRun"] = runs.actions
        limits["formulaSteps"] = screens.values.map(\.mostSteps).max() ?? 0
        limits["rowsPerList"] = screens.values.map(\.mostRows).max() ?? 0
        return Example(limits: limits, screens: screens, rowCosts: rowCosts)
    }

    /// The table as it's committed: keys sorted, indented, and ending in a line break, so the same counts always
    /// write the same bytes.
    func encoded() throws -> Data {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        return try encoder.encode(self) + Data("\n".utf8)
    }
}

extension RenderTree.Work {
    /// What this work takes beyond `less`, count by count.
    func beyond(_ less: RenderTree.Work) -> RenderTree.Work {
        var growth = RenderTree.Work()
        growth.nodes = nodes - less.nodes
        growth.mostRows = mostRows - less.mostRows
        growth.evaluations = evaluations - less.evaluations
        growth.steps = steps - less.steps
        growth.mostSteps = mostSteps - less.mostSteps
        growth.exhausted = exhausted - less.exhausted
        return growth
    }
}

/// A bound the baseline measures: its name, its standard value, the file whose doc comment cites what was measured,
/// and, for a bound a list's rows make grow, what one row more adds.
struct MeasuredBound: Sendable {
    /// What one row more in a list adds to a bound the rows make grow, which its sentence cites beside the sample's
    /// rows, as the sample content's few rows say little of a longer list.
    enum RowCost: Sendable {
        /// The steps one evaluation takes, as a formula that reads a whole list, such as a filter, takes more.
        case stepsOfOneEvaluation
        /// The nodes and steps drawing the list's screen takes.
        case drawing
    }

    let name: String
    let standard: Int
    /// The file that declares the bound, from the package's root.
    let file: String
    /// What one row more adds to the bound, which its sentence cites; nil for a bound rows don't make grow.
    var rowCost: RowCost?

    static let language = "Sources/NamusKitLanguage/Atoms/Limits.swift"
    static let renderer = "Sources/NamusKitRenderer/Atoms/RendererLimits.swift"

    /// Every bound measured: the language's on what one evaluation takes and what a definition says, and the
    /// renderer's on what a run does and how many rows a list draws.
    static let all = [
        MeasuredBound(
            name: "formulaSteps",
            standard: Limits.standard.formulaSteps,
            file: language,
            rowCost: .stepsOfOneEvaluation
        ),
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
        MeasuredBound(
            name: "rowsPerList",
            standard: RendererLimits.standard.rowsPerList,
            file: renderer,
            rowCost: .drawing
        )
    ]

    /// How the sentence a measured bound's doc comment holds starts.
    static let lead = "Measured: the example apps take at most"

    /// The sentence the bound's doc comment holds, as `table` measured it, with its numbers' thousands set apart by
    /// commas, as the docs write them; nil when the table doesn't hold the bound. A bound rows make grow names the
    /// sample's longest list and what one row more adds.
    func sentence(in table: WorkBaseline) -> String? {
        guard let row = table.limits[name] else { return nil }
        let style = IntegerFormatStyle<Int>().locale(Locale(identifier: "en_US"))
        let measured = "\(Self.lead) \(row.measured.formatted(style)), which leaves \(row.headroom.formatted(style))"
        guard let rowCost, let rows = table.limits["rowsPerList"]?.measured else { return measured + "." }
        let added = switch rowCost {
        case .stepsOfOneEvaluation: "\(table.rowCost.mostSteps.formatted(style)) steps to one evaluation"
        case .drawing:
            "\(table.rowCost.nodes.formatted(style)) nodes and \(table.rowCost.steps.formatted(style)) formula steps "
                + "to drawing its screen"
        }
        return measured + ", with lists of at most \(rows.formatted(style)) rows from the sample content; one row more "
            + "adds at most \(added)."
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
