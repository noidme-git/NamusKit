import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The composer's button, driven through its gesture's rules with the moments and movements a touch makes: no clock,
/// no waiting.
@MainActor
struct SendButtonTests {
    /// The moment each touch starts.
    static let start = Date(timeIntervalSince1970: 1_796_000_000)

    @Test("A tap sends, or saves; held half a second, Send asks to send later where the app can, else sends")
    func tapsAndHolds() {
        var gesture = SendButtonGesture()
        _ = gesture.pressed(at: Self.start, mode: .send)
        #expect(gesture.released(at: Self.start.addingTimeInterval(0.1), mode: .send, canSchedule: true) == [.send])
        _ = gesture.pressed(at: Self.start, mode: .send)
        #expect(gesture.released(at: Self.start.addingTimeInterval(0.6), mode: .send, canSchedule: true) == [.schedule])
        _ = gesture.pressed(at: Self.start, mode: .send)
        #expect(gesture.released(at: Self.start.addingTimeInterval(0.6), mode: .send, canSchedule: false) == [.send])
        _ = gesture.pressed(at: Self.start, mode: .save)
        #expect(gesture.released(at: Self.start.addingTimeInterval(0.6), mode: .save, canSchedule: true) == [.save])
        #expect(gesture.phase == .idle)
    }

    @Test("In record mode a press starts recording at once, and letting go sends it; under half a second, too short")
    func holdToRecord() {
        var gesture = SendButtonGesture()
        #expect(gesture.pressed(at: Self.start, mode: .record) == [.recordStarted])
        #expect(gesture.isPressed)
        #expect(gesture.released(at: Self.start.addingTimeInterval(3), mode: .record, canSchedule: false)
            == [.recordFinished])
        _ = gesture.pressed(at: Self.start, mode: .record)
        #expect(gesture.released(at: Self.start.addingTimeInterval(0.3), mode: .record, canSchedule: false)
            == [.recordCancelled(.tooShort)])
        #expect(gesture.recordingCount == 2)
        #expect(gesture.cancelCount == 1)
        #expect(gesture.phase == .idle)
    }

    @Test(
        "Sliding twice the minimum tap size towards the leading edge cancels, whichever way the language reads",
        arguments: [LayoutDirection.leftToRight, .rightToLeft]
    )
    func slideToCancel(direction: LayoutDirection) {
        let leading: CGFloat = direction == .leftToRight ? -1 : 1
        var gesture = SendButtonGesture()
        _ = gesture.pressed(at: Self.start, mode: .record)
        // Short of the distance, or towards the trailing edge: nothing.
        let short = CGSize(width: leading * (SendButtonGesture.cancelDistance - 1), height: 0)
        #expect(gesture.moved(by: short, layoutDirection: direction).isEmpty)
        let trailing = CGSize(width: -leading * SendButtonGesture.cancelDistance * 2, height: 0)
        #expect(gesture.moved(by: trailing, layoutDirection: direction).isEmpty)
        let far = CGSize(width: leading * SendButtonGesture.cancelDistance, height: 0)
        #expect(gesture.moved(by: far, layoutDirection: direction) == [.recordCancelled(.slid)])
        // The finger is still down: lifting it does nothing more.
        #expect(gesture.isPressed)
        #expect(gesture.released(at: Self.start.addingTimeInterval(2), mode: .record, canSchedule: false).isEmpty)
        #expect(gesture.phase == .idle)
    }

    @Test("Sliding up locks a recording; a tap on the locked button sends it")
    func slideToLock() {
        var gesture = SendButtonGesture()
        _ = gesture.pressed(at: Self.start, mode: .record)
        let upwards = CGSize(width: 0, height: -SendButtonGesture.lockDistance)
        #expect(gesture.moved(by: upwards, layoutDirection: .leftToRight) == [.recordLocked])
        #expect(gesture.phase == .locked)
        #expect(!gesture.isPressed)
        #expect(gesture.pressed(at: Self.start.addingTimeInterval(4), mode: .record).isEmpty)
        #expect(gesture.released(at: Self.start.addingTimeInterval(4.1), mode: .record, canSchedule: false)
            == [.recordFinished])
    }

    @Test("Activating the button without a touch sends or saves, starts a locked recording, or sends a locked one")
    func activation() {
        #expect(SendButtonLook.activation(mode: .send, phase: .idle) == [.send])
        #expect(SendButtonLook.activation(mode: .save, phase: .idle) == [.save])
        #expect(SendButtonLook.activation(mode: .record, phase: .idle) == [.recordStarted, .recordLocked])
        #expect(SendButtonLook.activation(mode: .record, phase: .locked) == [.recordFinished])
        var gesture = SendButtonGesture()
        gesture.apply([.recordStarted, .recordLocked], at: Self.start)
        #expect(gesture.phase == .locked)
    }

    @Test("It's called Send, Record voice message or Save, never by its gesture; a held recording shows in danger")
    func names() {
        let english = Locale(identifier: "en_IN")
        func name(_ mode: SendButton.Mode, _ phase: SendButtonGesture.Phase = .idle) -> String {
            BuiltStrings.string(SendButtonLook(mode: mode, phase: phase, tone: .accent).name, in: english)
        }
        #expect(name(.send) == "Send")
        #expect(name(.record) == "Record voice message")
        #expect(name(.save) == "Save")
        #expect(name(.record, .locked) == "Send")
        let held = SendButtonLook(mode: .record, phase: .recording(since: Self.start), tone: .accent)
        #expect(held.tone == .danger)
        #expect(held.systemImage == "waveform")
        #expect(SendButtonLook(mode: .record, phase: .idle, tone: .accent).systemImage == "mic.fill")
    }

    @Test("While recording, Send and Cancel are actions; on Send, Send later where the app schedules")
    func actions() {
        let recording = SendButtonLook(mode: .record, phase: .locked, tone: .accent).accessibility(canSchedule: true)
        #expect(recording.actions.map(\.name.english) == ["Send", "Cancel"])
        #expect(recording.actions.map { $0.action.value(as: SendButtonGesture.Output.self) }
            == [.recordFinished, .recordCancelled(.cancelled)])
        let send = SendButtonLook(mode: .send, phase: .idle, tone: .accent)
        #expect(send.accessibility(canSchedule: true).actions.map(\.name.english) == ["Send later"])
        #expect(send.accessibility(canSchedule: false).actions.isEmpty)
    }

    @Test("A recording starting or thrown away is announced; nothing else is")
    func announcements() {
        let english = Locale(identifier: "en_IN")
        func announced(_ output: SendButtonGesture.Output) -> String? {
            SendButtonLook.announcement(for: output).map { BuiltStrings.string($0, in: english) }
        }
        #expect(announced(.recordStarted) == "Recording")
        #expect(announced(.recordCancelled(.slid)) == "Recording cancelled")
        #expect(announced(.send) == nil)
        #expect(announced(.recordFinished) == nil)
    }

    @Test("Each output reaches the app once, the recorder told what happened, and the log names it, never the draft")
    func performing() {
        let sink = InMemoryLogSink()
        let events = SendButtonEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        let handed = HeldValue<[SendButtonGesture.Output]>([])
        for output in [SendButtonGesture.Output.send, .schedule, .recordStarted, .recordCancelled(.tooShort)] {
            SendButton.perform(output, source: .gesture, events: events) { handed.value.append($0) }
        }
        #expect(handed.value == [.send, .schedule, .recordStarted, .recordCancelled(.tooShort)])
        #expect(handed.value.map(\.recordingEvent) == [nil, nil, .started, .cancelled(.tooShort)])
        #expect(sink.entries.map(\.message) == [
            "sendTapped", "scheduleRequested", "recordStarted source=gesture", "tooShort",
            "recordCancelled reason=tooShort"
        ])
        #expect(sink.entries.map(\.level) == [.info, .info, .info, .warning, .info])
    }

    @Test("It takes taps over the minimum area and Voice Control answers to its name")
    func target() {
        let applied = AppliedAccessibilityReading.values(in: SendButton(mode: .record) {})
        #expect(applied.contains(ButtonChromeLook.labelAccessibility))
        #expect(applied.contains { $0.inputLabels.first?.spokenEnglish == "Record voice message" })
    }

    @Test("Its tokens change the theme's for it alone")
    func tokens() {
        #expect(SendButtonTokens().resolvedTone == .accent)
        #expect(SendButtonTokens().resolvedControlSize == .large)
        let components = Theme.Components(sendButton: SendButtonTokens(tone: .success))
        #expect(components.overriddenNames == ["sendButton"])
    }
}
