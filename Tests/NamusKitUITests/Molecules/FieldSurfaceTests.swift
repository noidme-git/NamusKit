import NamusKitCore
import Testing
@testable import NamusKitUI

struct FieldSurfaceTests {
    @Test(
        "A field that turns or shows up invalid writes a warning, one valid again a debug entry, a valid one nothing",
        arguments: [
            ValidityChange(wasInvalid: false, isInvalid: false, written: []),
            ValidityChange(wasInvalid: false, isInvalid: true, written: ["warning invalid"]),
            ValidityChange(wasInvalid: true, isInvalid: true, written: ["warning invalid"]),
            ValidityChange(wasInvalid: true, isInvalid: false, written: ["debug valid"])
        ]
    )
    func validityLogs(change: ValidityChange) {
        let sink = InMemoryLogSink()
        FieldEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
            .validityChanged(from: change.wasInvalid, to: change.isInvalid)
        #expect(sink.entries.map { "\($0.level) \($0.message)" } == change.written)
    }
}

/// A field's validity before and after a change (the same when it appears), and the entries it must write.
struct ValidityChange: Sendable {
    let wasInvalid: Bool
    let isInvalid: Bool
    let written: [String]
}
