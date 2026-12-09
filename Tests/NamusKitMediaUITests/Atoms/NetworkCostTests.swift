import Network
import Testing
@testable import NamusKitMediaUI

@Suite("What a network costs")
struct NetworkCostTests {
    @Test("Low Data Mode makes any network constrained; otherwise an expensive one is metered", arguments: [
        (false, false, NetworkCost.unmetered),
        (true, false, .metered),
        (false, true, .constrained),
        (true, true, .constrained)
    ])
    func cost(isExpensive: Bool, isConstrained: Bool, expected: NetworkCost) {
        #expect(NetworkCost(isExpensive: isExpensive, isConstrained: isConstrained) == expected)
    }

    @Test("A path has a cost only once it's satisfied; one with no network, or waiting for a connection, has none")
    func status() {
        #expect(NetworkCost(status: .satisfied, isExpensive: true, isConstrained: false) == .metered)
        #expect(NetworkCost(status: .unsatisfied, isExpensive: false, isConstrained: false) == nil)
        #expect(NetworkCost(status: .requiresConnection, isExpensive: false, isConstrained: false) == nil)
    }

    @Test("Each cost has a name of its own for logs")
    func logNames() {
        let names = Set(NetworkCost.allCases.map(\.logName))
        #expect(names.count == NetworkCost.allCases.count)
    }
}
