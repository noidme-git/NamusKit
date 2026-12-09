import Testing
@testable import NamusKitUI

/// A code in groups: how it splits, how many groups go on a row, and what VoiceOver reads.
struct CodeGroupsTextTests {
    /// A code, its group length, and the groups it splits into.
    struct SplitCase: Sendable {
        let code: String
        let groupLength: Int
        let groups: [String]
    }

    @Test("A code splits into groups of the length asked for, dropping spaces and line breaks", arguments: [
        SplitCase(code: "0521713906452", groupLength: 5, groups: ["05217", "13906", "452"]),
        SplitCase(code: "ab12 cd34\nef56", groupLength: 4, groups: ["ab12", "cd34", "ef56"]),
        SplitCase(code: "123", groupLength: 0, groups: ["1", "2", "3"]),
        SplitCase(code: "", groupLength: 5, groups: [])
    ])
    func split(of testCase: SplitCase) {
        #expect(CodeGroups.split(testCase.code, groupLength: testCase.groupLength) == testCase.groups)
    }

    @Test("As many groups go on a row as fit, up to four, and never more than there are")
    func columns() {
        #expect(CodeGroups.columnChoices(groupCount: 12) == [4, 3, 2, 1])
        #expect(CodeGroups.columnChoices(groupCount: 2) == [2, 1])
        #expect(CodeGroups.columnChoices(groupCount: 0) == [1])
        #expect(CodeGroups.rows(count: 5, columns: 2) == [[0, 1], [2, 3], [4]])
        #expect(CodeGroups.rows(count: 0, columns: 4).isEmpty)
    }

    @Test("VoiceOver reads one group at a time, spelling out its characters")
    func reading() {
        let reading = CodeGroups.reading(of: "05217")
        #expect(reading.label == .characters("05217"))
        #expect(reading.englishLabel == "05217")
        #expect(!reading.isHidden && reading.traits == [])
    }
}
