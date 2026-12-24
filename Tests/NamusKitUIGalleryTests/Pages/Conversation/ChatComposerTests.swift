import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// A conversation's composer, drawn over a conversation an app's model holds: its send button and its recording bar
/// share one recording, so whichever ends it, the next tap does what the draft asks, and a recording the bar holds
/// never gets a second one started over it.
@MainActor
struct ChatComposerTests {
    private let now = SampleChats.moment

    /// After the bar's Delete, the send button stayed locked: its next tap asked to send a recording that was gone,
    /// and the draft wasn't sent.
    @Test("A recording locked from the send button and deleted from the bar leaves Send to send the draft at once")
    func deleteFromBarThenSend() async throws {
        let model = HeldThread(ChatThread(.oneToOne, now: now), now: now)
        let drawn = DrawnAccessibility(ComposerHost(model: model).frame(width: PhoneScreen.width))
        try drawn.activate(named: "Record voice message")
        #expect(model.thread.composing == .recording(since: now, isLocked: true))
        await Self.redraw(drawn, untilOffering: "Delete recording")
        try drawn.activate(named: "Delete recording")
        #expect(!model.thread.composing.isRecording)
        // The send button hears the recording end as the composer next updates: with nothing written, it's the
        // microphone again.
        await Self.redraw(drawn, untilOffering: "Record voice message")
        model.thread.draft = "See you at the gate"
        await Self.redraw(drawn, untilOffering: "Send")
        try drawn.activate(named: "Send")
        #expect(model.thread.messages.last?.content == .text("See you at the gate"))
        #expect(model.thread.draft.isEmpty)
    }

    /// The idle send button beside a recording the page opened on started a new recording in its place.
    @Test("Opened on a locked recording, the send button stands by and starts no second one; the bar's Send sends it")
    func barHoldsRecording() async throws {
        let model = HeldThread(ChatThread(.recording, now: now), now: now)
        let recording = model.thread.composing
        let drawn = DrawnAccessibility(ComposerHost(model: model).frame(width: PhoneScreen.width))
        try drawn.activate(named: "Record voice message")
        drawn.redraw()
        #expect(model.thread.composing == recording, "the send button started no recording over it")
        try drawn.activate(named: "Send")
        await settle(drawn) { !model.thread.composing.isRecording }
        #expect(model.thread.messages.last?.content == .voice(length: .seconds(12)))
    }

    /// The names of what the drawn composer offers to activate, in English, as Voice Control's "Tap" reads them.
    private static func names(in drawn: DrawnAccessibility) -> [String] {
        drawn.applied.filter { $0.activation != nil }.compactMap { $0.label.words?.spokenEnglish }
    }

    /// Draws `drawn` again until it offers `name`, letting the main actor run the updates its model's last change
    /// scheduled first: at most 20 turns, so a name that never comes fails the test rather than holding it.
    private static func redraw(_ drawn: DrawnAccessibility, untilOffering name: String) async {
        await settle(drawn) { names(in: drawn).contains(name) }
    }

    @Test("The send button stands by only while the bar alone holds a recording")
    func standsBy() {
        let recording = ChatComposing.recording(since: now, isLocked: true)
        #expect(ChatComposerLook.barHoldsRecording(recording, sendButtonRecords: false))
        #expect(!ChatComposerLook.barHoldsRecording(recording, sendButtonRecords: true))
        #expect(!ChatComposerLook.barHoldsRecording(.writing, sendButtonRecords: false))
    }
}

/// A conversation as an app's model holds it, with the moment its actions run at.
@MainActor
@Observable
private final class HeldThread {
    var thread: ChatThread
    let now: Date

    init(_ thread: ChatThread, now: Date) {
        self.thread = thread
        self.now = now
    }
}

/// The composer of the conversation `model` holds, as its screen draws it, every action run at the model's moment.
private struct ComposerHost: View {
    @Bindable var model: HeldThread

    var body: some View {
        ChatComposer(thread: model.thread, draft: $model.thread.draft) { action in
            model.thread.perform(action, at: model.now)
        }
    }
}
