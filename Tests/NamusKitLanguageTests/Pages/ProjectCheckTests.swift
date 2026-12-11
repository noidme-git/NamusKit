import Foundation
import Testing
@testable import NamusKitLanguage

/// The entry build tools call: a report on a folder, and the lock for a valid one.
@Suite struct ProjectCheckTests {
    let check = ProjectCheck(vocabulary: TestVocabulary.standard)

    @Test(arguments: ExampleProjects.names)
    func theExamplesAreValidWithNoWarnings(name: String) {
        let report = check.validate(projectAt: ExampleProjects.folder(name))
        #expect(report.isValid, "\(report.diagnostics.map(\.description))")
        #expect(report.warnings.isEmpty, "\(report.warnings.map(\.description))")
        #expect(report.screenCount == 2)
        #expect(report.nodeCount > 0)
    }

    @Test func aReportListsErrorsAndWarningsWithTheirPlaces() throws {
        let project = TestProject.minimal
            .adding(words: ["home.spare": "Spare"])
            .home(body: #"{ "type": "Text", "props": { "text": "Hello" } }"#)
        try TemporaryBundle.withFolder(project.projectFiles) { folder in
            let report = check.validate(projectAt: folder, checksLock: false)
            #expect(report.isValid == false)
            #expect(report.errors.map(\.code) == [.textNeedsWords])
            #expect(report.errors.first?.file == "screens/home.namus.json")
            #expect(report.errors.first?.pointer.description == "/body/props/text")
            #expect(report.warnings.map(\.code) == [.unusedString])
            #expect(report.screenCount == 1)
            #expect(report.nodeCount == 0)
        }
    }

    @Test func theLockIsWrittenOnlyForAValidProjectAndThenPasses() throws {
        try TemporaryBundle.withFolder(TestProject.minimal.projectFiles) { folder in
            #expect(check.validate(projectAt: folder).errors.map(\.code) == [.lockMissing])
            let lock = try check.lockFile(forProjectAt: folder, renderer: "0.1.0")
            try lock.write(to: folder.appending(path: HashLock.fileName))
            #expect(check.validate(projectAt: folder).isValid)
        }
        let invalid = TestProject.minimal.home(body: #"{ "type": "Carousel" }"#).projectFiles
        try TemporaryBundle.withFolder(invalid) { folder in
            #expect(throws: LanguageError.self) { try check.lockFile(forProjectAt: folder, renderer: "0.1.0") }
        }
    }

    @Test func aDiagnosticReadsAsOneLine() throws {
        let project = TestProject.minimal.home(body: #"{ "type": "Carousel" }"#)
        try TemporaryBundle.withFolder(project.projectFiles) { folder in
            let line = try #require(check.validate(projectAt: folder, checksLock: false).errors.first).description
            #expect(line.hasPrefix("screens/home.namus.json#/body/type: error N0311 unknownComponent: "))
        }
    }
}
