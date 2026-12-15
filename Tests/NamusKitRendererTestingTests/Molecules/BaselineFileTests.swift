import Foundation
import NamusKitLanguage
import Testing

/// The one rule for the baseline table: written only when a run asks for it, and every difference reported, written
/// or not.
@Suite struct BaselineFileTests {
    let measured = Data(#"{ "limits" : { "runDepth" : { "measured" : 1 } } }"#.utf8)
    let older = Data(#"{ "limits" : { "runDepth" : { "measured" : 0 } } }"#.utf8)
    /// How the problem a run without the flag reports ends.
    let howToRecord = "run the tests with NAMUSKIT_UPDATE_BASELINE=1 to record it"

    /// Runs `body` with the table's place in a folder of its own, holding `contents` when given, and removes it after.
    func withTable(holding contents: Data?, _ body: (URL) throws -> Void) throws {
        let folder = FileManager.default.temporaryDirectory.appending(path: "baseline-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let url = folder.appending(path: "WorkBaseline.json")
        if let contents { try contents.write(to: url) }
        try body(url)
    }

    @Test func aTableThatHoldsWhatWasMeasuredPassesAndStaysAsItIs() throws {
        try withTable(holding: measured) { url throws in
            #expect(try BaselineFile.check(measured, against: url, recording: false).isEmpty)
            #expect(try BaselineFile.check(measured, against: url, recording: true).isEmpty)
            #expect(try Data(contentsOf: url) == measured)
        }
    }

    @Test func aMissingTableIsReportedAndNotWritten() throws {
        try withTable(holding: nil) { url throws in
            let problems = try BaselineFile.check(measured, against: url, recording: false)
            #expect(problems.first == "WorkBaseline.json is missing: \(howToRecord)")
            #expect(problems.contains("limits.runDepth.measured: none → 1"))
            #expect(!FileManager.default.fileExists(atPath: url.path(percentEncoded: false)))
        }
    }

    @Test func aDifferentTableIsReportedLeafByLeafAndKeptAsItIs() throws {
        try withTable(holding: older) { url throws in
            let problems = try BaselineFile.check(measured, against: url, recording: false)
            #expect(problems == [
                "WorkBaseline.json differs from what was measured: \(howToRecord)",
                "limits.runDepth.measured: 0 → 1"
            ])
            #expect(try Data(contentsOf: url) == older)
        }
    }

    @Test func theFlagWritesADifferentTableAndStillSaysWhatChanged() throws {
        try withTable(holding: older) { url throws in
            let problems = try BaselineFile.check(measured, against: url, recording: true)
            #expect(problems.first?.hasPrefix("Recorded WorkBaseline.json anew") == true)
            #expect(problems.contains("limits.runDepth.measured: 0 → 1"))
            #expect(try Data(contentsOf: url) == measured)
        }
    }

    @Test func onlyTheFlagSetToOneLetsARunRecord() {
        #expect(BaselineFile.isRecording(in: ["NAMUSKIT_UPDATE_BASELINE": "1"]))
        #expect(!BaselineFile.isRecording(in: [:]))
        #expect(!BaselineFile.isRecording(in: ["NAMUSKIT_UPDATE_BASELINE": "0"]))
        #expect(!BaselineFile.isRecording(in: ["NAMUSKIT_UPDATE_BASELINE": "yes"]))
        #expect(!BaselineFile.isRecording(in: ["NAMUSKIT_UPDATE_SCHEMAS": "1"]))
    }
}
