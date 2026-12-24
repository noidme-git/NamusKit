import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A component's slot read by what it holds, not by its type: a slot filled with an `if` that's false holds nothing,
/// as one left out does, where its type said it held something.
@MainActor
struct SlotReaderTests {
    /// The parts a slot held each time its reader drew.
    private final class Reading {
        var counts: [Int] = []

        func note(_ count: Int) {
            counts.append(count)
        }
    }

    /// How many parts `slot` holds, as its reader reads it.
    private static func parts(in slot: some View) -> Int? {
        let reading = Reading()
        _ = Stage(
            SlotReader(slot) { parts in
                let count = parts.count
                Color.clear
                    .frame(width: 1, height: 1)
                    .onAppear { reading.note(count) }
            }
        )
        return reading.counts.last
    }

    @Test("A slot left out, or filled with an `if` that's false, holds nothing; a filled one holds its parts")
    func readsWhatItHolds() {
        let showsTotal = false
        #expect(Self.parts(in: EmptyView()) == 0)
        #expect(Self.parts(in: Group {
            if showsTotal {
                Text(verbatim: "₹499")
            }
        }) == 0, "an `if` that's false isn't an EmptyView, and holds nothing")
        #expect(Self.parts(in: Text(verbatim: "₹499")) == 1)
        #expect(Self.parts(in: Group {
            Text(verbatim: "₹499")
            Text(verbatim: "Incl. of all taxes")
        }) == 2)
    }

    @Test("Its content draws whether the slot holds something or not, so what's around the slot keeps its state")
    func drawsEither() {
        #expect(Self.parts(in: EmptyView()) != nil, "drawn with no parts")
        #expect(Self.parts(in: Text(verbatim: "₹499")) != nil, "drawn with its parts")
    }
}
