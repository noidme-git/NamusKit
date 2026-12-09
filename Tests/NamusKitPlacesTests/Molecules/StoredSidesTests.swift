import Foundation
import NamusKitCore
import Testing
@testable import NamusKitPlaces

@Suite("The sides kept across launches")
struct StoredSidesTests {
    let store = InMemoryKeyValueStore()

    @Test("A side kept is read back at the next launch, and forgetting it, or keeping unknown, leaves no entry")
    func keptAcrossLaunches() {
        var sides = StoredSides(store: store, key: "sides", log: .disabled)
        sides.keep(.inside, for: "home")
        sides.keep(.outside, for: "school")
        sides.keep(.unknown, for: "school")
        sides.keep(.outside, for: "station")
        sides.keep(nil, for: "station")

        let relaunched = StoredSides(store: store, key: "sides", log: .disabled)
        #expect(relaunched["home"] == .inside)
        #expect(relaunched["school"] == nil)
        #expect(relaunched["station"] == nil)
    }

    @Test("Sides that can't be read are left out, and the next side kept writes over them")
    func unreadable() {
        let broken = InMemoryKeyValueStore(["sides": Data("[1, 2".utf8)])
        var sides = StoredSides(store: broken, key: "sides", log: .disabled)
        #expect(sides["home"] == nil)
        sides.keep(.inside, for: "home")
        #expect(StoredSides(store: broken, key: "sides", log: .disabled)["home"] == .inside)
    }
}
