import SwiftUI
import Testing
@testable import NamusKitUI

struct ShipmentStageTests {
    @Test("A stage is identified by its step")
    func identity() {
        let step = ProgressStep(id: "out-for-delivery", title: Text("Out for delivery"), state: .current)
        let stage = ShipmentStage(step, exception: Text("Delivery attempted"))
        #expect(stage.id == "out-for-delivery")
        #expect(stage.step == step)
    }

    @Test("A stage has no exception unless the app gives one")
    func noException() {
        let stage = ShipmentStage(ProgressStep(id: "packed", title: Text("Packed"), state: .complete))
        #expect(stage.exception == nil)
    }
}
