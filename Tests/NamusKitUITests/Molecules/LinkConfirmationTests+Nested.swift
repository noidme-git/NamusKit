import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Links tapped inside two confirmations, drawn: one question, asked by the outer one; a link refused or opened once;
/// and an app's own action between the two, which gets a link only once the person chose to open it.
extension LinkConfirmationTests {
    @Test("A link card in a view that confirms links asks once, in the outer question, and opens once on Open")
    func nestedAsksOnce() async throws {
        let log = ComponentLog()
        var opened: [URL] = []
        let asked = HeldValue<AskedLink?>(nil)
        let url = try Self.url("https://example.com/guide")
        let destination = try Self.destination("https://example.com/guide")
        let link = LinkSummary(destination: destination, title: Text(verbatim: "A guide"))
        let drawn = DrawnAccessibility(
            LinkCard(link)
                .confirmsOpeningLinks(.always)
                .environment(\.openURL, OpenURLAction { opened.append($0); return .handled })
                .log(log.log)
                .overlayPreferenceValue(AskedLinkKey.self) { question -> Color in
                    asked.value = question
                    return Color.clear
                }
        )
        try drawn.activate()
        #expect(log.sink.entries.filter { $0.category == LinkConfirmationEvents.category }.map(\.message)
            == ["asked punycode=false userInfo=false"])
        // The question shows once the outer confirmation's view draws again.
        for _ in 0..<20 where asked.value == nil {
            await Task.yield()
            drawn.redraw()
        }
        let question = try #require(asked.value, "the outer confirmation asks")
        #expect(question.destination == destination)
        #expect(opened.isEmpty)
        question.open()
        #expect(opened == [url], "opened once, through the app's openURL")
        let written = log.sink.entries.filter { $0.category == LinkConfirmationEvents.category }
            .map(LogCoverageTests.Written.init)
        #expect(written == [
            LogCoverageTests.Written(.notice, "asked punycode=false userInfo=false"),
            LogCoverageTests.Written(.info, "opened asked=true")
        ])
    }

    @Test(
        "A card that asks inside a view that asks only of untrusted links asks once, in the outer question",
        arguments: [true, false]
    )
    func nestedStricterAsksOnce(opens: Bool) async throws {
        let log = ComponentLog()
        var opened: [URL] = []
        let asked = HeldValue<AskedLink?>(nil)
        let url = try Self.url("https://example.com/guide")
        let link = LinkSummary(destination: try Self.destination("https://example.com/guide"))
        let drawn = DrawnAccessibility(
            LinkCard(link)
                .confirmsOpeningLinks(.whenUntrusted)
                .environment(\.openURL, OpenURLAction { opened.append($0); return .handled })
                .log(log.log)
                .overlayPreferenceValue(AskedLinkKey.self) { question -> Color in
                    asked.value = question
                    return Color.clear
                }
        )
        try drawn.activate()
        for _ in 0..<20 where asked.value == nil {
            await Task.yield()
            drawn.redraw()
        }
        let question = try #require(asked.value, "the card asks, though the view around it wouldn't")
        #expect(opened.isEmpty)
        if opens {
            question.open()
        } else {
            question.cancel()
        }
        // Open goes through the action around the outer view, which doesn't take the link again: one "opened".
        #expect(opened == (opens ? [url] : []))
        let written = log.sink.entries.filter { $0.category == LinkConfirmationEvents.category }
            .map(LogCoverageTests.Written.init)
        #expect(written == [
            LogCoverageTests.Written(.notice, "asked punycode=false userInfo=false"),
            LogCoverageTests.Written(.info, opens ? "opened asked=true" : "cancelled")
        ])
    }

    /// An action the app set between two confirmations got every link the inner one would ask about or refuse, with
    /// no question: the inner one handed such a link on to whatever action was around it.
    @Test("With the app's own action between two confirmations, a link that asks reaches it only after Open, once")
    func actionBetweenAsksFirst() async throws {
        let log = ComponentLog()
        let between = HeldValue<[URL]>([])
        let outer = HeldValue<[URL]>([])
        let asked = HeldValue<AskedLink?>(nil)
        let destination = try Self.destination("https://xn--bnk-6cd.example/pay")
        let drawn = DrawnAccessibility(
            LinkCard(LinkSummary(destination: destination))
                .environment(\.openURL, OpenURLAction { between.value.append($0); return .handled })
                .confirmsOpeningLinks(.whenUntrusted)
                .environment(\.openURL, OpenURLAction { outer.value.append($0); return .handled })
                .log(log.log)
                .overlayPreferenceValue(AskedLinkKey.self) { question -> Color in
                    asked.value = question
                    return Color.clear
                }
        )
        try drawn.activate()
        #expect(between.value.isEmpty, "the app's action gets nothing before the person answers")
        for _ in 0..<20 where asked.value == nil {
            await Task.yield()
            drawn.redraw()
        }
        let question = try #require(asked.value, "the outer confirmation's question asks")
        #expect(question.destination == destination)
        #expect(between.value.isEmpty)
        question.open()
        #expect(between.value == [destination.url], "after Open, through the action around the card, once")
        #expect(outer.value.isEmpty, "the outer confirmation hands it on to nobody else")
        let written = log.sink.entries.filter { $0.category == LinkConfirmationEvents.category }
            .map(LogCoverageTests.Written.init)
        #expect(written == [
            LogCoverageTests.Written(.notice, "asked punycode=true userInfo=false"),
            LogCoverageTests.Written(.info, "opened asked=true")
        ])
    }

    @Test("With the app's own action between two confirmations, a link of another scheme is refused before it")
    func actionBetweenRefuses() throws {
        let log = ComponentLog()
        let between = HeldValue<[URL]>([])
        let drawn = DrawnAccessibility(
            OpensLink(url: try Self.url("tel:+919876543210"))
                .confirmsOpeningLinks(.whenUntrusted)
                .environment(\.openURL, OpenURLAction { between.value.append($0); return .handled })
                .confirmsOpeningLinks(.whenUntrusted)
                .log(log.log)
        )
        try drawn.activate()
        #expect(between.value.isEmpty, "never handed to the app's action")
        #expect(log.sink.entries.filter { $0.category == LinkConfirmationEvents.category }
            .map(LogCoverageTests.Written.init) == [LogCoverageTests.Written(.warning, "refused")])
    }

    @Test(
        "A link neither confirmation asks about opens once through the action around the inner one, written once",
        arguments: [true, false]
    )
    func neitherAsks(actionBetween: Bool) throws {
        let log = ComponentLog()
        let between = HeldValue<[URL]>([])
        let outer = HeldValue<[URL]>([])
        let url = try Self.url("https://example.com/guide")
        let inner = OpensLink(url: url).confirmsOpeningLinks(.whenUntrusted)
        let drawn = DrawnAccessibility(
            Group {
                if actionBetween {
                    inner.environment(\.openURL, OpenURLAction { between.value.append($0); return .handled })
                } else {
                    inner
                }
            }
            .confirmsOpeningLinks(.whenUntrusted)
            .environment(\.openURL, OpenURLAction { outer.value.append($0); return .handled })
            .log(log.log)
        )
        try drawn.activate()
        #expect(between.value == (actionBetween ? [url] : []))
        #expect(outer.value == (actionBetween ? [] : [url]), "the outer confirmation hands it on as it is")
        #expect(log.sink.entries.filter { $0.category == LinkConfirmationEvents.category }.map(\.message)
            == ["opened asked=false"])
    }
}

/// A control that opens its link through the `openURL` action around it when VoiceOver activates it, as a link in a
/// message's words opens through it when tapped.
private struct OpensLink: View {
    /// What activating it does.
    enum Tap: Hashable, Sendable {
        case open
    }

    let url: URL

    @Environment(\.openURL) private var openURL

    var body: some View {
        Color.clear
            .frame(width: 44, height: 44)
            .viewAccessibility(ViewAccessibility(activation: ViewAccessibility.ActionValue(Tap.open))) { (_: Tap) in
                openURL(url)
            }
    }
}
