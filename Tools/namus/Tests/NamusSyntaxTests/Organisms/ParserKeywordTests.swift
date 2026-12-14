import Testing
@testable import NamusSyntax

/// The parser takes a word as a member's or a declaration's first word exactly where the keyword table puts it
/// (4.10.2), so a change to the table is a change to what the parser reads.
struct ParserKeywordTests {
    @Test func aWordStartsAMemberWhereTheTablePutsIt() throws {
        let contextual = Keyword.allCases.filter { !$0.isHard && !Keyword.reservedWords.contains($0.rawValue) }
        for keyword in contextual {
            let error = try #require(parsed("screen A() {\n  \(keyword.rawValue) 5\n}\n").firstError)
            // A member's first word says what it takes next; any other word is read as a property's name.
            let readAsAProperty = error.message.hasPrefix("Expected `:` and a value after")
            #expect(readAsAProperty != keyword.positions.contains(.memberStart), "\(keyword): \(error.message)")
        }
    }

    @Test func aWordStartsADeclarationWhereTheTablePutsIt() throws {
        for keyword in Keyword.allCases {
            let code = try #require(parsed("type A {\n} \(keyword.rawValue)\n").firstError?.code)
            // A word that starts another declaration on the line is N1036 (5.12, step 3). An import comes only
            // before the declarations (5.2), and `package` starts a package manifest, which is one (5.3).
            let startsADeclaration = keyword != .import
                && (keyword.positions.contains(.declarationStart) || keyword.positions.contains(.packageManifest))
            #expect((code == .missingLineBreak) == startsADeclaration, "\(keyword): \(code)")
        }
    }
}
