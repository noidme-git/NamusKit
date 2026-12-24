import NamusKitUITesting
import Testing

/// The shape every entry the kit's components write has, as the tests at every level check it.
struct WrittenTests {
    @Test("An entry's shape takes an event's name and the kit's own fields, never free text", arguments: [
        ("cancelled thumb=upper", true), ("settled lowerBand=1 upperBand=3", true), ("shown id=<id:0a1b2c>", true),
        ("failed error=LoaderError.timedOut", true), ("drag cancelled", false), ("chosen title=Kq3 Private", false),
        ("Opened", false), ("settled band=", false)
    ])
    func entryShape(message: String, fits: Bool) {
        #expect(Written.hasEntryShape(message) == fits)
    }
}
