import NamusKitRealtime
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

    @Test("A network monitor's path costs what its network costs; one with no network has no cost")
    func path() {
        #expect(NetworkCost(NetworkPath(interface: .wifi)) == .unmetered)
        #expect(NetworkCost(NetworkPath(interface: .cellular, isExpensive: true)) == .metered)
        #expect(NetworkCost(NetworkPath(interface: .wifi, isExpensive: true, isConstrained: true)) == .constrained)
        #expect(NetworkCost(.unavailable) == nil)
    }

    @Test("Each cost has a name of its own for logs")
    func logNames() {
        let names = Set(NetworkCost.allCases.map(\.logName))
        #expect(names.count == NetworkCost.allCases.count)
    }
}
