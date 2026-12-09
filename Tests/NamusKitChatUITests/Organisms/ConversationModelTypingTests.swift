import Foundation
import NamusKitChatUI
import NamusKitMessaging
import NamusKitTesting
import NamusKitUI
import Testing

/// Someone composing shows until they stop, a message from them arrives, or they go quiet for the timeout, timed on
/// the clock the model is given.
@MainActor
@Suite(.timeLimit(.minutes(1)))
struct ConversationModelTypingTests {
    @Test("Someone composing shows, once, with what they're composing now")
    func shows() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: asha.author)
        model.updateComposing(.text, by: asha.author)
        #expect(model.composingAuthors == [ComposingAuthor(author: asha.author, kind: .text)])
        model.updateComposing(.audio, by: asha.author)
        #expect(model.composingAuthors == [ComposingAuthor(author: asha.author, kind: .audio)])
    }

    @Test("People composing show in the order they started")
    func order() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: ravi.author)
        model.updateComposing(.media, by: asha.author)
        model.updateComposing(.text, by: ravi.author)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id, asha.author.id])
    }

    @Test("Someone who stopped goes at once")
    func stops() {
        let model = makeModel(ScriptedConversationService())
        model.updateComposing(.text, by: asha.author)
        model.updateComposing(.text, by: ravi.author)
        model.updateComposing(nil, by: asha.author)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id])
        model.updateComposing(nil, by: asha.author)
        #expect(model.composingAuthors.map(\.id) == [ravi.author.id])
    }

    @Test("Someone unheard for the timeout goes")
    func timesOut() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), clock: clock)
        model.updateComposing(.text, by: asha.author)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(6))
        await settle()
        #expect(model.composingAuthors.count == 1)
        clock.advance(by: .seconds(1))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("Hearing someone again puts their timeout off")
    func refreshPutsOff() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), clock: clock)
        model.updateComposing(.text, by: asha.author)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        model.updateComposing(.text, by: asha.author)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(5))
        await settle()
        #expect(model.composingAuthors.count == 1)
        clock.advance(by: .seconds(2))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("Each person times out on their own")
    func eachOnTheirOwn() async {
        let clock = ManualClock()
        let model = makeModel(ScriptedConversationService(), composingTimeout: .seconds(10), clock: clock)
        model.updateComposing(.text, by: asha.author)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        model.updateComposing(.text, by: ravi.author)
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(6))
        #expect(await eventually { model.composingAuthors.map(\.id) == [ravi.author.id] })
        await clock.waitForSleepers(count: 1)
        clock.advance(by: .seconds(4))
        #expect(await eventually { model.composingAuthors.isEmpty })
    }

    @Test("A message from someone composing ends their indicator")
    func messageEndsComposing() async {
        let service = ScriptedConversationService()
        let model = makeModel(service)
        await model.start()
        model.updateComposing(.text, by: asha.author)
        model.updateComposing(.text, by: ravi.author)
        await service.deliver(incoming("Done typing", id: "a", from: asha, at: 1))
        #expect(await eventually { model.composingAuthors.map(\.id) == [ravi.author.id] })
    }

    @Test("Stopping the model forgets who was composing")
    func stopForgets() async {
        let model = makeModel(ScriptedConversationService())
        await model.start()
        model.updateComposing(.text, by: asha.author)
        model.stop()
        #expect(model.composingAuthors.isEmpty)
    }
}
