import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct TransferOverlayTests {
    @Test("Each state shows its button and ring: download, then cancel with a ring, try again, nothing once complete")
    func states() {
        let notStarted = TransferOverlayLook(state: .notStarted(byteCount: 2_400_000), direction: .download)
        #expect(notStarted.button?.systemImage == "arrow.down")
        #expect(notStarted.button?.action == .start)
        #expect(notStarted.ring == .absent)
        let upload = TransferOverlayLook(state: .notStarted(byteCount: nil), direction: .upload)
        #expect(upload.button?.systemImage == "arrow.up")
        let waiting = TransferOverlayLook(state: .waiting, direction: .download)
        #expect(waiting.button?.action == .cancel)
        #expect(waiting.ring == .turning)
        let moving = TransferOverlayLook(state: .transferring(progress: 0.4), direction: .download)
        #expect(moving.ring == .filling(0.4))
        let unknown = TransferOverlayLook(state: .transferring(progress: nil), direction: .download)
        #expect(unknown.ring == .turning)
        let failed = TransferOverlayLook(state: .failed, direction: .upload)
        #expect(failed.button?.action == .retry)
        #expect(TransferOverlayLook(state: .complete, direction: .download).button == nil)
    }

    @Test("VoiceOver hears one button by what it does, then the size, how far it's gone, or that it's waiting")
    func words() {
        let english = Locale(identifier: "en_IN")
        func read(_ state: TransferState, _ direction: TransferOverlay.Direction) -> (String?, String?) {
            let accessibility = TransferOverlayLook(state: state, direction: direction).accessibility
            return (accessibility.englishLabel, accessibility.englishValue)
        }
        #expect(read(.waiting, .download) == ("Cancel Download", "Waiting"))
        #expect(read(.transferring(progress: 0.42), .upload).0 == "Cancel Sending")
        let moving = TransferOverlayLook(state: .transferring(progress: 0.42), direction: .upload).accessibility
        #expect(moving.value == PercentReading.spokenValue(0.42))
        #expect(read(.failed, .download).0 == "Try Again")
        #expect(read(.notStarted(byteCount: nil), .upload) == ("Send", nil))
        let sized = TransferOverlayLook(state: .notStarted(byteCount: 2_400_000), direction: .download)
        #expect(sized.accessibility.value?.string(in: english)?.contains("MB") == true)
        let accessibility = sized.accessibility
        #expect(accessibility.element == .ignoringParts)
        #expect(accessibility.traits == .isButton)
        #expect(accessibility.activation?.value(as: TransferOverlayLook.Action.self) == .start)
        #expect(accessibility.inputLabels.map(\.english) == ["Download"])
        #expect(TransferOverlayLook(state: .complete, direction: .download).accessibility.isHidden)
    }

    @Test("Finishing and failing are announced once, in the direction's words; other changes aren't")
    func announcements() {
        let english = Locale(identifier: "en_IN")
        func announced(
            _ previous: TransferState,
            _ next: TransferState,
            _ direction: TransferOverlay.Direction
        ) -> String? {
            TransferOverlayLook.announcement(
                from: TransferOverlayLook.Phase(previous),
                to: TransferOverlayLook.Phase(next),
                direction: direction
            )
            .map { BuiltStrings.string($0, in: english) }
        }
        #expect(announced(.transferring(progress: 0.9), .complete, .download) == "Download complete")
        #expect(announced(.transferring(progress: 0.9), .failed, .upload) == "Sending failed")
        #expect(announced(.failed, .failed, .upload) == nil)
        #expect(announced(.waiting, .transferring(progress: 0.1), .download) == nil)
    }

    /// Every transfer that ended under an overlay was announced, the app's own downloads too: a conversation's photos
    /// downloading as they arrived broke into what VoiceOver read, once each.
    @Test("Only a transfer a person acted on announces its end; one the app runs on its own ends without a word")
    func following() {
        let english = Locale(identifier: "en_IN")
        var following = TransferFollowing()
        func step(_ previous: TransferState, _ next: TransferState, _ direction: TransferOverlay.Direction) -> String? {
            following.step(
                from: TransferOverlayLook.Phase(previous),
                to: TransferOverlayLook.Phase(next),
                direction: direction
            )
            .map { BuiltStrings.string($0, in: english) }
        }
        // The app downloads on its own: nothing is announced, its end included.
        #expect(step(.notStarted(byteCount: nil), .waiting, .download) == nil)
        #expect(step(.waiting, .transferring(progress: 0.5), .download) == nil)
        #expect(step(.transferring(progress: 0.5), .complete, .download) == nil)
        #expect(step(.transferring(progress: 0.5), .failed, .download) == nil)
        // The person taps Download: its end is announced, once.
        following.tapped()
        #expect(step(.notStarted(byteCount: nil), .waiting, .download) == nil)
        #expect(following.isFollowing, "a transfer under way is still the person's")
        #expect(step(.transferring(progress: 0.9), .complete, .download) == "Download complete")
        #expect(!following.isFollowing, "it follows no further than the end")
        #expect(step(.complete, .failed, .download) == nil)
        // Try Again after the app's own failure, on something the person sends.
        following.tapped()
        #expect(step(.failed, .transferring(progress: 0.1), .upload) == nil)
        #expect(step(.transferring(progress: 0.1), .failed, .upload) == "Sending failed")
        // Stop: the transfer comes to rest, and the app's restart after it is its own.
        following.tapped()
        #expect(step(.transferring(progress: 0.4), .cancelled, .download) == nil)
        #expect(step(.cancelled, .waiting, .download) == nil)
        #expect(step(.waiting, .complete, .download) == nil)
    }

    @Test("A moving transfer's state is written once for each quarter, never its size or file")
    func phases() {
        #expect(TransferOverlayLook.Phase(.transferring(progress: 0.1)) == .transferring(quarter: 0))
        #expect(TransferOverlayLook.Phase(.transferring(progress: 0.2)) == .transferring(quarter: 0))
        #expect(TransferOverlayLook.Phase(.transferring(progress: 0.6)) == .transferring(quarter: 2))
        #expect(TransferOverlayLook.Phase(.transferring(progress: 1)) == .transferring(quarter: 3))
        let sink = InMemoryLogSink()
        let events = TransferOverlayEvents(log: Log(category: "app", sink: sink, minimumLevel: .debug))
        events.phaseChanged(.transferring(quarter: 2))
        events.phaseChanged(.transferring(quarter: nil))
        events.phaseChanged(.complete)
        #expect(sink.entries.map(\.message) == [
            "stateChanged state=transferring quarter=2", "stateChanged state=transferring",
            "stateChanged state=complete"
        ])
    }

    @Test("A tap writes what it asked for, by direction, and runs it")
    func taps() {
        let sink = InMemoryLogSink()
        let events = TransferOverlayEvents(log: Log(category: "app", sink: sink))
        let ran = HeldValue<[TransferOverlayLook.Action]>([])
        for (action, direction) in [
            (TransferOverlayLook.Action.start, TransferOverlay.Direction.download), (.start, .upload),
            (.cancel, .download), (.retry, .upload)
        ] {
            TransferOverlay.perform(action, direction: direction, events: events) { ran.value.append($0) }
        }
        #expect(ran.value == [.start, .start, .cancel, .retry])
        #expect(sink.entries.map(\.message) == ["downloadTapped", "sendTapped", "cancelTapped", "retryTapped"])
    }

    @Test("Its tokens change the theme's for it alone")
    func tokens() {
        #expect(TransferOverlayTokens().resolvedRingTone == .accent)
        #expect(TransferOverlayTokens().resolvedControlSize == .large)
        let components = Theme.Components(transferOverlay: TransferOverlayTokens(ringTone: .success))
        #expect(components.overriddenNames == ["transferOverlay"])
    }
}
