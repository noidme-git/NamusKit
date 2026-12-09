import Foundation
import NamusKitCore
import Testing
@testable import NamusKitMediaUI

extension LogCoverageTests {
    @Test("Picks and changes write at info, refusals and bad input at warning, limits at notice")
    func pickerActions() {
        let first = makeItem("a")
        let second = makeItem("b")
        let third = makeItem("c")
        let hidden = makeItem("hidden", isConcealed: true)
        let model = MediaPickerModel(
            limits: SelectionLimits(maximumCount: 2),
            selection: [hidden, first, first, second],
            log: log
        )
        model.select(first)
        model.select(third)
        model.dismissRefusal()
        model.deselect(second.id)
        model.deselect(second.id)
        model.select(third)
        model.move(fromOffsets: IndexSet(integer: 0), toOffset: 2)
        model.move(fromOffsets: IndexSet(integer: 5), toOffset: 0)
        model.limits = SelectionLimits(maximumCount: 3)
        model.limits = SelectionLimits(maximumCount: 1)
        model.select(second)
        _ = model.finish()
        model.deselectAll()
        model.select(first)
        model.deselectAll()

        expectEntry(.warning, picker, "Left out 2 of the 4 items picked already")
        expectEntry(.debug, picker, "Item \(token(first)) is picked already, at 1 of 2")
        expectEntry(.warning, picker, "Didn't pick item \(token(third)): limitReached")
        expectEntry(.debug, picker, "The refusal was dismissed")
        expectEntry(.info, picker, "Took item \(token(second)) out of the selection; picks left: 1")
        expectEntry(.debug, picker, "Item \(token(second)) isn't picked")
        expectEntry(.info, picker, "Picked item \(token(third)): 2 of at most 2")
        expectEntry(.info, picker, "Moved picked items: 1")
        expectEntry(.warning, picker, "Didn't move picked items: the offsets are outside the selection of 2")
        expectEntry(.notice, picker, "The limits changed; every pick still fits: 2")
        expectEntry(.notice, picker, "The limits changed; picks that no longer fit: 1, picks left: 1")
        expectEntry(.info, picker, "Picked item \(token(second)) in place of item \(token(third))")
        expectEntry(.info, picker, "Finished picking; items picked: 1")
        expectEntry(.debug, picker, "Nothing is picked")
        expectEntry(.info, picker, "Took every item out of the selection: 1")
        expectNothingPersonal()
    }
}
