import Foundation
@testable import NamusKitNostr
import Testing

/// The relay held to the store rules the relay vectors record, as a relay's own tests hold that relay to them.
extension InMemoryRelayTests {
    @Test func theRelayKeepsTheStoreRulesTheVectorsRecord() async throws {
        let cases = try CommittedVectors.cases(
            of: "store-rules",
            as: CommittedVectors.Case<StoreRules.Input, StoreRules.Expect>.self
        )

        #expect(cases.isEmpty == false)
        for vector in cases {
            #expect(await StoreRules.replay(vector.input) == vector.expect, "\(vector.name)")
        }
    }
}
