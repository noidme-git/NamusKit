import Foundation
import Testing
@testable import NamusSyntax

/// The table of built-in effects against the spec's own table (8.11.2), so a new effect, or a renamed one, fails here
/// until the one table follows it. A25 reads this table where a view goes.
struct BuiltInEffectTests {
    /// The effects that 8.11.2's table names by their two names: the rows whose first column holds only calls in
    /// backticks, such as `navigate.back()`, `navigate.dismiss()`. The rows of an assignment, an action, an endpoint
    /// and a capability say more than that, and name no built-in effect.
    private func effectsOfTheSpec() throws -> Set<String> {
        let rows = try Specification.section("8.11.2 Effects")
            .filter { $0.hasPrefix("| ") && !$0.hasPrefix("| Effect") && !$0.hasPrefix("|---") }
        var effects: Set<String> = []
        for row in rows {
            let cell = try #require(row.split(separator: "|").first)
            let outsideBackticks = cell.split(separator: "`", omittingEmptySubsequences: false).enumerated()
                .filter { $0.offset % 2 == 0 }
                .map(\.element)
                .joined()
            guard outsideBackticks.allSatisfy({ $0 == " " || $0 == "," }) else { continue }
            for call in Specification.backtickedWords(in: cell) {
                effects.insert(String(call.prefix { $0 != "(" }))
            }
        }
        return effects
    }

    @Test func theBuiltInEffectsAreTheSpecsTable() throws {
        let effects = try effectsOfTheSpec()
        #expect(effects.count == 13)
        #expect(Set(BuiltInEffect.allCases.map(\.rawValue)) == effects)
    }

    @Test func anEffectIsFoundByItsTwoNames() {
        #expect(BuiltInEffect(area: "navigate", name: "back") == .navigateBack)
        #expect(BuiltInEffect(area: "share", name: "padding") == nil)
        #expect(BuiltInEffect(area: "calendar", name: "add") == nil)
    }
}
