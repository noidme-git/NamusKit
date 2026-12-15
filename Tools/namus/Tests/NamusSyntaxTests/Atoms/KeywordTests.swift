import Foundation
import Testing
@testable import NamusSyntax

/// The keyword table against the spec's own lists (4.10), so a change to the surface syntax in the spec fails here
/// until the one table follows it.
struct KeywordTests {
    private func words(inFirstBlockOf heading: String) throws -> Set<String> {
        let block = try #require(Specification.codeBlocks(in: heading).first)
        return Set(block.split(whereSeparator: \.isWhitespace).map(String.init))
    }

    private func keywords(at position: Keyword.Position) -> Set<String> {
        Set(Keyword.allCases.filter { $0.positions.contains(position) }.map(\.rawValue))
    }

    @Test func theHardKeywordsAreTheSpecs() throws {
        #expect(keywords(at: .everywhere) == (try words(inFirstBlockOf: "4.10.1 Hard keywords")))
        #expect(Set(Keyword.allCases.filter(\.isHard).map(\.rawValue)) == keywords(at: .everywhere))
    }

    @Test func theReservedWordsAreTheSpecs() throws {
        #expect(Keyword.reservedWords == (try words(inFirstBlockOf: "4.10.3 Reserved words")))
    }

    @Test func theBuiltInTypeNamesAndConstraintWordsAreTheSpecs() throws {
        #expect(keywords(at: .builtInType) == (try words(inFirstBlockOf: "4.10.5 Built-in type names")))
        let sentence = try #require(Specification.paragraphs(in: "4.10.5 Built-in type names")
            .first { $0.contains("constraint words") })
        let words = Specification.backtickedWords(in: sentence).filter { $0.allSatisfy(\.isLetter) }
        #expect(keywords(at: .constraint) == Set(words))
    }

    @Test func theContextualKeywordsAreTheSpecsTable() throws {
        let positions: [String: Keyword.Position] = [
            "start of a declaration": .declarationStart,
            "start of a member": .memberStart,
            "in a parameter list": .parameterList,
            "in the block of a view call (an atom or a component)": .viewCallBlock,
            "in an alert": .alert,
            "in an example or a test": .exampleOrTest,
            "in a `for` head": .forHead,
            "in a type": .type
        ]
        let rows = try Specification.section("4.10.2 Contextual keywords")
            .filter { $0.hasPrefix("| ") && !$0.hasPrefix("| Position") }
        #expect(rows.count == positions.count)
        var found: [Keyword.Position: Set<String>] = [:]
        for row in rows {
            let columns = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            let position = try #require(positions[String(columns[0])], "A row the table doesn't map: \(row)")
            found[position, default: []].formUnion(Specification.backtickedWords(in: columns[1]))
        }
        for (position, words) in found {
            #expect(keywords(at: position) == words, "\(position)")
        }
    }

    @Test func theWordTheMemberTableNamesIsTheSpecs() throws {
        // 5.11 names one Identifier in a row of its own: `body` followed by `{` is N1051, not a member.
        let rows = try Specification.section("5.11 Lookahead and ambiguities")
            .filter { $0.hasPrefix("| the Identifier `") }
        let words = rows.flatMap { row in
            Specification.backtickedWords(in: row.split(separator: "|")[0]).prefix(1)
        }
        #expect(words == ["body"])
        #expect(keywords(at: .bodyBlock) == Set(words))
        #expect(!Keyword.body.positions.contains(.memberStart) && !Keyword.body.isHard)
    }

    @Test func everyWordOfTheTableIsInTheSpec() {
        let positions = Set(Keyword.allCases.flatMap(\.positions))
        #expect(positions == Set(Keyword.Position.allCases))
        #expect(Keyword.package.positions == [.packageManifest] && Keyword.reservedWords.contains("package"))
        #expect(Keyword.with.positions == [.recordUpdate] && Keyword.reservedWords.contains("with"))
    }
}

/// The lexical and syntax codes against the tables of 4.14 and 5.12, so a code's number and name never move.
struct DiagnosticCodeTests {
    @Test func theSourceTextCodesAreTheTableOfLexicalDiagnostics() throws {
        let rows = try Specification.section("4.14 Lexical diagnostics").filter { $0.hasPrefix("| N10") }
        let table = rows.map { row in
            let columns = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            return "\(columns[0]) \(columns[1])"
        }
        #expect(table.count == 23)
        #expect(DiagnosticCode.sourceText.map { "\($0) \($0.name)" } == table)
    }

    @Test func theSyntaxCodesAreTheSyntaxRowsOfTheTableOfSyntaxDiagnostics() throws {
        let rows = try Specification.section("5.12 Syntax diagnostics").filter { $0.hasPrefix("| N10") }
        let table = rows.compactMap { row -> String? in
            let columns = row.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }
            return columns[2] == "syntax" ? "\(columns[0]) \(columns[1])" : nil
        }
        #expect(table.count == 18)
        #expect(DiagnosticCode.syntax.map { "\($0) \($0.name)" } == table)
    }

    @Test func aCodeIsWrittenWithFourDigits() {
        #expect(DiagnosticCode.forbiddenCharacter.description == "N1003")
        #expect(DiagnosticCode(104, "fileTooLarge").description == "N0104")
    }
}
