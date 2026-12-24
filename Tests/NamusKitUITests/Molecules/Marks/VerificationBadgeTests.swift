import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct VerificationBadgeTests {
    static let builtInKinds: [VerificationKind] = [.identity, .photo, .phone, .email, .purchase, .seller]

    @Test("A tap to explain writes the kit's kind at info, then runs the app's explanation")
    func explainBuiltIn() {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug)
        let taps = TapCount()
        VerificationBadge(.purchase) { taps.count += 1 }.explain(log: log)
        #expect(taps.count == 1)
        #expect(sink.entries.map { "\($0.level) \($0.category) \($0.message)" } == [
            "info ui.verification-badge explainTapped kind=purchase"
        ])
    }

    @Test("A custom kind's tap writes only 'custom' and its identifier, redacted")
    func explainCustom() throws {
        let sink = InMemoryLogSink()
        let log = Log(category: "app", sink: sink, minimumLevel: .debug, redactor: Redactor(salt: Data(count: 32)))
        let kind = VerificationKind.custom(id: "background-check", title: Text("Background"), systemImage: "shield")
        VerificationBadge(kind) {}.explain(log: log)
        let message = try #require(sink.entries.first?.message)
        #expect(message.wholeMatch(of: #/explainTapped kind=custom id=<id:[0-9a-f]{6}>/#) != nil)
        #expect(!message.contains("background-check"))
    }

    @Test("With the disabled log, a tap still runs the app's explanation")
    func disabledLog() {
        let taps = TapCount()
        VerificationBadge(.photo) { taps.count += 1 }.explain(log: .disabled)
        #expect(taps.count == 1)
    }

    /// A verified purchase and a verified seller shared the seal, so without their words a row of badges couldn't
    /// tell them apart.
    @Test("Each of the kit's kinds has a symbol of its own: a purchase a sealed receipt, a seller a seal")
    func symbols() {
        let symbols = Self.builtInKinds.map(\.badgeSymbol)
        #expect(Set(symbols).count == symbols.count)
        #expect(VerificationKind.purchase.badgeSymbol == "checkmark.seal.text.page.fill")
        #expect(VerificationKind.seller.badgeSymbol == "checkmark.seal.fill")
    }

    @Test("A custom kind shows the app's symbol and words")
    func custom() {
        let title = Text(verbatim: "Background checked")
        let kind = VerificationKind.custom(id: "background", title: title, systemImage: "shield")
        #expect(kind.badgeSymbol == "shield")
        #expect(kind.badgeTitle == title)
    }

    @Test("A badge that explains tells VoiceOver what activating it does, apart from what it reads as its label")
    func hint() {
        #expect(VerificationBadge.explainHint.english == "Shows what was checked")
        for kind in Self.builtInKinds {
            #expect(kind.badgeTitle != Text.kit("Shows what was checked"), "\(kind)")
        }
    }

    @Test("The kit's kinds read in the kit's own words, each different")
    func words() {
        let titles = Self.builtInKinds.map(\.badgeTitle)
        for (index, title) in titles.enumerated() {
            #expect(!titles[(index + 1)...].contains(title), "\(Self.builtInKinds[index])")
        }
    }
}

/// How many times an action ran.
@MainActor
private final class TapCount {
    var count = 0
}

@MainActor
struct VerificationBadgeAccessibilityTests {
    @Test("VoiceOver reads a badge as one element, by its kind's words, whether or not they show")
    func words() {
        let expected: [(VerificationKind, Text)] = [
            (.identity, .kit("Identity verified")), (.photo, .kit("Photo verified")), (.phone, .kit("Phone verified")),
            (.email, .kit("Email verified")), (.purchase, .kit("Verified purchase")),
            (.seller, .kit("Verified seller")),
            (.custom(id: "background", title: Text(verbatim: "Background checked"), systemImage: "shield"),
             Text(verbatim: "Background checked"))
        ]
        for (kind, words) in expected {
            #expect(kind.badgeAccessibility.element == .ignoringParts)
            #expect(kind.badgeAccessibility.label == .words(.given(words)))
        }
    }

    @Test("A badge that explains is a button VoiceOver says shows what was checked, named by the badge's words")
    func explains() {
        #expect(VerificationBadge.explainAccessibility.englishHint == "Shows what was checked")
        #expect(VerificationBadge.explainAccessibility.label == .own)
        #expect(!VerificationBadge.explainAccessibility.isHidden)
    }
}
