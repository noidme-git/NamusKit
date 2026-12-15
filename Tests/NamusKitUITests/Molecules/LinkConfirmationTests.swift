import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct LinkConfirmationTests {
    static let english = Locale(identifier: "en_IN")

    /// `address` as a URL, which the tests' addresses always are.
    static func url(_ address: String) throws -> URL {
        try #require(URL(string: address))
    }

    /// Where `address` goes.
    static func destination(_ address: String) throws -> LinkDestination {
        try #require(LinkDestination(url: url(address)))
    }

    @Test("Every web link asks first where it should; only an address that could pass for another asks otherwise")
    func decisions() throws {
        let plain = "https://example.com/guide"
        let punycode = "https://xn--80ak6aa92e.com/"
        let named = "https://someone@example.com/"
        #expect(LinkConfirmationLook.decision(for: try Self.url(plain), confirmation: .always)
            == .ask(try Self.destination(plain)))
        #expect(LinkConfirmationLook.decision(for: try Self.url(plain), confirmation: .whenUntrusted)
            == .open(try Self.destination(plain)))
        #expect(LinkConfirmationLook.decision(for: try Self.url(punycode), confirmation: .whenUntrusted)
            == .ask(try Self.destination(punycode)))
        #expect(LinkConfirmationLook.decision(for: try Self.url(named), confirmation: .whenUntrusted)
            == .ask(try Self.destination(named)))
    }

    @Test(
        "A link of any other scheme does nothing, whatever the confirmation",
        arguments: ["tel:+919876543210", "javascript:alert(1)", "file:///etc/hosts", "mailto:someone@example.com"],
        LinkConfirmation.allCases
    )
    func refused(address: String, confirmation: LinkConfirmation) throws {
        #expect(LinkConfirmationLook.decision(for: try Self.url(address), confirmation: confirmation) == .refuse)
    }

    @Test("Inside another confirmation a link is left to it, unless this one asks where that one would open at once")
    func nestedDecisions() throws {
        let plain = "https://example.com/guide"
        let named = "https://someone@example.com/"
        func decision(
            _ address: String,
            _ own: LinkConfirmation,
            around: LinkConfirmation
        ) throws -> LinkConfirmationLook.Decision {
            LinkConfirmationLook.decision(for: try Self.url(address), confirmation: own, around: around)
        }
        // The confirmation around asks, or opens at once, as this one would: it's theirs, so a tap asks once.
        #expect(try decision(plain, .always, around: .always) == .passOn)
        #expect(try decision(plain, .whenUntrusted, around: .whenUntrusted) == .passOn)
        #expect(try decision(named, .always, around: .whenUntrusted) == .passOn)
        #expect(try decision(plain, .whenUntrusted, around: .always) == .passOn)
        #expect(try decision("tel:+919876543210", .always, around: .always) == .passOn)
        // Only this one asks: it asks, in the question the outermost presents.
        #expect(try decision(plain, .always, around: .whenUntrusted) == .ask(try Self.destination(plain)))
        // What its own inside asks of: the strictest of the two.
        #expect(LinkConfirmation.always.strictest(.whenUntrusted) == .always)
        #expect(LinkConfirmation.whenUntrusted.strictest(.always) == .always)
        #expect(LinkConfirmation.whenUntrusted.strictest(nil) == .whenUntrusted)
    }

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

    @Test("The question warns first, then names the host the link reaches, then shows the whole address")
    func message() throws {
        let destination = try Self.destination("https://someone@xn--80ak6aa92e.com/pay")
        let paragraphs = LinkConfirmationLook.message(for: destination, in: Self.english)
            .components(separatedBy: "\n\n")
        #expect(paragraphs.count == 4)
        #expect(paragraphs.first?.contains("another alphabet") == true)
        #expect(paragraphs[1].contains("@"))
        #expect(paragraphs[2] == "It goes to xn--80ak6aa92e.com.")
        #expect(paragraphs.last == destination.displayString)
        let plain = try Self.destination("https://example.com/guide")
        #expect(LinkConfirmationLook.message(for: plain, in: Self.english)
            == "It goes to example.com.\n\n\(plain.displayString)")
    }

    @Test("Its title and buttons are the kit's words")
    func words() {
        #expect(String(localized: LinkConfirmationLook.title) == "Open this link?")
        #expect(String(localized: LinkConfirmationLook.openWords) == "Open")
        #expect(String(localized: LinkConfirmationLook.cancelWords) == "Cancel")
    }

    @Test("Each tap is written at its level with what the address is like, never the address or the host")
    func written() throws {
        let log = ComponentLog()
        let events = LinkConfirmationEvents(log: log.log)
        var asked: [LinkDestination] = []
        for (address, confirmation) in [
            ("https://example.com/guide", LinkConfirmation.always),
            ("https://someone@example.com/", .whenUntrusted),
            ("https://example.com/guide", .whenUntrusted),
            ("javascript:alert(1)", .always)
        ] {
            _ = LinkConfirmationLook.handle(
                try Self.url(address),
                confirmation: confirmation,
                opening: OpenURLAction { _ in .handled },
                events: events
            ) {
                asked.append($0)
            }
        }
        #expect(asked == [try Self.destination("https://example.com/guide"), try Self.destination(
            "https://someone@example.com/"
        )])
        #expect(log.written == [
            LogCoverageTests.Written(.notice, "asked punycode=false userInfo=false"),
            LogCoverageTests.Written(.notice, "asked punycode=false userInfo=true"),
            LogCoverageTests.Written(.info, "opened asked=false"),
            LogCoverageTests.Written(.warning, "refused")
        ])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("example") && !$0.message.contains("someone") })
    }

    @Test("Open opens the link through the app's openURL, written as opened after asking")
    func open() throws {
        let log = ComponentLog()
        let opened = HeldValue<URL?>(nil)
        let destination = try Self.destination("https://example.com/guide")
        let openURL = OpenURLAction { url in
            opened.value = url
            return .handled
        }
        LinkConfirmationLook.open(destination, with: openURL, events: LinkConfirmationEvents(log: log.log))
        #expect(opened.value == destination.url)
        #expect(log.written == [LogCoverageTests.Written(.info, "opened asked=true")])
    }

    @Test(
        "A link opened at once and one opened after asking both go through the openURL action around the view",
        arguments: LinkConfirmation.allCases
    )
    func throughOuterAction(confirmation: LinkConfirmation) throws {
        let opened = HeldValue<[URL]>([])
        let outer = OpenURLAction { url in
            opened.value.append(url)
            return .handled
        }
        let events = LinkConfirmationEvents(log: ComponentLog().log)
        let destination = try Self.destination("https://example.com/guide")
        var asked: LinkDestination?
        _ = LinkConfirmationLook.handle(
            destination.url,
            confirmation: confirmation,
            opening: outer,
            events: events
        ) { asked = $0 }
        if let asked {
            #expect(confirmation == .always)
            LinkConfirmationLook.open(asked, with: outer, events: events)
        } else {
            #expect(confirmation == .whenUntrusted)
        }
        #expect(opened.value == [destination.url])
    }

    @Test("Asking adds nothing VoiceOver reads: the words and their link read as the system reads them")
    func addsNothing() throws {
        let linked = try AttributedString(markdown: "Read [the guide](https://example.com/guide) first.")
        let words = Text(linked).confirmsOpeningLinks()
        #expect(AppliedAccessibilityReading.values(in: words).isEmpty)
    }
}
