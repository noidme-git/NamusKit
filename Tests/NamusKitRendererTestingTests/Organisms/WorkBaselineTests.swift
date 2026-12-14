import Foundation
import NamusKitLanguage
import NamusKitRenderer
import NamusKitRendererTesting
import Testing

/// The work the example apps take, measured, and checked against the table committed beside this file,
/// `WorkBaseline.json`, and against the limits: every screen under every setting its golden draws it under, each
/// formula's steps, the nodes and rows drawn, the definitions' nesting and lengths, and the longest run.
///
/// A change that makes the examples take more or less work fails here, with each count that changed, until the table
/// is recorded again with `NAMUSKIT_UPDATE_BASELINE=1` and reviewed. A count past its limit is reported, never raised
/// to fit, and each measured limit's doc comment cites the table's numbers.
@MainActor
@Suite(.timeLimit(.minutes(3)))
struct WorkBaselineTests {
    /// The table, beside this file.
    static let table = URL(filePath: #filePath).deletingLastPathComponent().appending(path: "WorkBaseline.json")

    @Test func theExamplesTakeTheWorkTheTableRecords() async throws {
        let baseline = try await WorkBaseline.measure()
        let recording = BaselineFile.isRecording(in: ProcessInfo.processInfo.environment)
        for problem in try BaselineFile.check(try baseline.encoded(), against: Self.table, recording: recording) {
            Issue.record(Comment(rawValue: problem))
        }
        for (name, row) in baseline.limits.sorted(by: { $0.key < $1.key }) {
            #expect(row.measured <= row.limit, "The examples take \(row.measured) of \(name), past its \(row.limit)")
        }
        for (example, measured) in baseline.examples.sorted(by: { $0.key < $1.key }) {
            for (screen, work) in measured.screens.sorted(by: { $0.key < $1.key }) {
                #expect(work.exhausted == 0, "A formula on \(example)/\(screen) ran out of steps")
            }
        }
    }

    @Test(arguments: ExampleProjects.names)
    func theBaselineDrawsEveryScreenOfTheExample(_ name: String) async throws {
        let app = try await ExampleRun.app(name)
        #expect(Set(ExampleScreen.all.filter { $0.example == name }.map(\.screen)) == Set(app.screens.keys))
    }

    @Test func eachMeasuredLimitCitesTheTable() throws {
        let table = try JSONDecoder().decode(WorkBaseline.self, from: Data(contentsOf: Self.table))
        #expect(Set(table.limits.keys) == Set(MeasuredBound.all.map(\.name)))
        for bound in MeasuredBound.all {
            let source = try String(contentsOf: ExampleProjects.root.appending(path: bound.file), encoding: .utf8)
            let sentence = MeasuredBound.sentence(for: try #require(table.limits[bound.name]))
            #expect(
                MeasuredBound.comment(of: bound.name, in: source).contains(sentence),
                "\(bound.name) in \(bound.file) should say: \(sentence)"
            )
        }
        for file in [MeasuredBound.language, MeasuredBound.renderer] {
            let source = try String(contentsOf: ExampleProjects.root.appending(path: file), encoding: .utf8)
            let cited = source.components(separatedBy: MeasuredBound.lead).count - 1
            #expect(cited == MeasuredBound.all.count { $0.file == file }, "\(file) cites a bound not measured")
        }
    }
}
