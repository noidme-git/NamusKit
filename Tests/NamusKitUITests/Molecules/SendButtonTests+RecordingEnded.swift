import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

/// A recording the app ends without the button, as a recording bar's Delete does: the button hears it through
/// `isRecording`, so its next tap does what its mode says.
extension SendButtonTests {
    @Test("A recording the app ends elsewhere ends on the button too, held or locked; a press on Send stays its own")
    func recordingEndedElsewhere() {
        var locked = SendButtonGesture()
        locked.apply([.recordStarted, .recordLocked], at: Self.start)
        locked.recordingEnded()
        #expect(locked.phase == .idle)
        #expect(SendButtonLook.activation(mode: .send, phase: locked.phase) == [.send])

        var held = SendButtonGesture()
        _ = held.pressed(at: Self.start, mode: .record)
        held.recordingEnded()
        #expect(held.phase == .idle)
        let lifted = held.released(at: Self.start.addingTimeInterval(2), mode: .record, canSchedule: false)
        #expect(lifted.isEmpty, "the finger that held it lifts with nothing more")

        var pressing = SendButtonGesture()
        _ = pressing.pressed(at: Self.start, mode: .send)
        pressing.recordingEnded()
        #expect(pressing.phase == .pressing(since: Self.start))
    }

    /// A tap on Send after a recording bar's Delete sent the recording that was gone, and never the draft.
    @Test("Drawn, a locked recording the app ends through `isRecording` leaves the next activation to send the draft")
    func drawnRecordingEnded() async throws {
        var locked = SendButtonGesture()
        locked.apply([.recordStarted, .recordLocked], at: Self.start)
        let host = HeldSendButton(gesture: locked)
        let drawn = DrawnAccessibility(SendButtonHost(model: host).environment(\.locale, Locale(identifier: "en")))
        host.isRecording = false
        host.mode = .send
        // The button hears it as it next updates: its Cancel, a recording's, goes then.
        await settle(drawn) {
            !drawn.applied.contains { $0.actions.contains { $0.name.spokenEnglish == "Cancel" } }
        }
        try drawn.activate(named: "Send")
        #expect(host.handed == [.sent])
    }
}

/// What a send button is given and what it hands back, as an app's model holds them.
@MainActor
@Observable
private final class HeldSendButton {
    /// What the button hands the app.
    enum Handed: Equatable {
        case sent
        case recorded(SendButton.RecordingEvent)
    }

    var mode = SendButton.Mode.record
    var isRecording = true
    var handed: [Handed] = []
    let gesture: SendButtonGesture

    init(gesture: SendButtonGesture) {
        self.gesture = gesture
    }
}

/// A send button over `model`, its press and slide starting at the model's gesture.
private struct SendButtonHost: View {
    let model: HeldSendButton

    var body: some View {
        SendButton(
            mode: model.mode,
            isRecording: model.isRecording,
            onSend: { model.handed.append(.sent) },
            onSchedule: nil,
            onRecord: { model.handed.append(.recorded($0)) },
            gesture: model.gesture
        )
    }
}
