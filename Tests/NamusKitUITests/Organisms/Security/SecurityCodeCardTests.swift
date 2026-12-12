import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The security code card: its words, its copy, its announcements, its log, its layout and its tokens.
@MainActor
struct SecurityCodeCardTests {
    static let english = Locale(identifier: "en_IN")
    static let code = "37281 04815 99210 66473 12058 74391"

    /// Where a test's copies go.
    @MainActor
    final class Copies {
        var strings: [String] = []
    }

    @Test("Its words: the card's and QR code's names, its buttons, the announcements and the changed code's warning")
    func words() {
        #expect(String(localized: SecurityCodeCardLook.codeName) == "Security code")
        #expect(String(localized: SecurityCodeCardLook.qrCodeName) == "QR code")
        #expect(String(localized: SecurityCodeCardLook.scanName) == "Scan code")
        #expect(String(localized: SecurityCodeCardLook.markName) == "Mark as verified")
        #expect(String(localized: SecurityCodeCardLook.markedVerified) == "Marked as verified")
        #expect(
            String(localized: SecurityCodeCardLook.changedWords)
                == "This code has changed since you verified it. Compare it again."
        )
    }

    @Test("Drawn, it's a group named Security code: the QR code by its name, with no Copy of its own, and buttons")
    func drawn() {
        let card = SecurityCodeCard(code: Self.code, payload: "pairing") {} onMarkVerified: {}
        let applied = AppliedAccessibilityReading.values(in: card.frame(width: 340))
        #expect(applied.contains(SecurityCodeCardLook.accessibility))
        #expect(SecurityCodeCardLook.accessibility.element == .container)
        #expect(AccessibilityWords(SecurityCodeCardLook.accessibility).label == "Security code")
        let code = applied.first { AccessibilityWords($0).label == "QR code" }
        #expect(code != nil)
        #expect(code?.actions.isEmpty == true, "the written code is the one people copy")
        #expect(applied.filter { $0 == ButtonChromeLook.labelAccessibility }.count >= 3, "scan, copy, mark")
    }

    @Test("Without a way to scan, there's no Scan code; once verified, no Mark as verified")
    func buttons() {
        func labels(_ card: SecurityCodeCard) -> Int {
            AppliedAccessibilityReading.values(in: card.frame(width: 340))
                .filter { $0 == ButtonChromeLook.labelAccessibility }
                .count
        }
        let full = labels(SecurityCodeCard(code: Self.code, payload: "pairing") {} onMarkVerified: {})
        let noScan = labels(SecurityCodeCard(code: Self.code, payload: "pairing", onMarkVerified: {}))
        let verified = labels(SecurityCodeCard(code: Self.code, payload: "pairing", status: .verified) {})
        #expect(noScan == full - 1)
        #expect(verified < full, "Mark as verified gives way to the verified mark")
    }

    @Test("Copy puts the written code on the pasteboard, announces Copied and is written at info, never the code")
    func copies() {
        let log = ComponentLog()
        let copies = Copies()
        let heard = HeardAnnouncements()
        SecurityCodeCardLook.copy(
            Self.code,
            to: Pasteboard { copies.strings.append($0) },
            events: SecurityCodeCardEvents(log: log.log),
            announcer: Announcer { heard.announce($0) },
            locale: Self.english
        )
        #expect(copies.strings == [Self.code])
        #expect(heard.words == ["Copied"])
        #expect(log.written == [LogCoverageTests.Written(.info, "copied")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("37281") })
    }

    @Test("Becoming verified while it shows announces Marked as verified, changing announces the warning, once")
    func announcesVerified() {
        let heard = HeardAnnouncements()
        func card(_ status: SecurityCodeCard.Status) -> some View {
            SecurityCodeCard(code: Self.code, payload: "pairing", status: status) {} onMarkVerified: {}
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Self.english)
        }
        let stage = Stage(card(.unverified))
        stage.show(card(.verified))
        stage.show(card(.changed))
        stage.show(card(.unverified))
        #expect(heard.words == [
            "Marked as verified", "This code has changed since you verified it. Compare it again."
        ], "the banner stays quiet, so the warning is said once")
        #expect(SecurityCodeCardLook.announcement(for: .unverified) == nil)
    }

    @Test("A changed code's warning is the kit's banner: a group with its words as one element; none otherwise")
    func warningIsBanner() {
        func banners(_ status: SecurityCodeCard.Status) -> (groups: Int, words: Int) {
            let card = SecurityCodeCard(code: Self.code, payload: "pairing", status: status) {} onMarkVerified: {}
            let applied = AppliedAccessibilityReading.values(in: card.frame(width: 340))
            return (
                applied.filter { $0 == Banner<EmptyView>.accessibility }.count,
                applied.filter { $0 == Banner<EmptyView>.wordsAccessibility }.count
            )
        }
        let changed = banners(.changed)
        let unverified = banners(.unverified)
        #expect(changed.groups == unverified.groups + 1)
        #expect(changed.words == unverified.words + 1)
    }

    @Test("A changed code is written at warning as it shows; scan and mark at info; never the code or the payload")
    func logs() {
        let log = ComponentLog()
        let events = SecurityCodeCardEvents(log: log.log)
        events.appeared(.unverified)
        events.appeared(.changed)
        events.changed(.verified)
        events.changed(.changed)
        events.disappeared()
        var scanned = 0
        var marked = 0
        SecurityCodeCardLook.scan(events: events) { scanned += 1 }
        SecurityCodeCardLook.markVerified(events: events) { marked += 1 }
        #expect(scanned == 1 && marked == 1)
        #expect(log.written == [
            LogCoverageTests.Written(.warning, "changedShown"),
            LogCoverageTests.Written(.warning, "changedShown"),
            LogCoverageTests.Written(.info, "scanTapped"),
            LogCoverageTests.Written(.info, "markedVerified")
        ])
    }

    @Test(
        "It draws inside its frame, with its warning, in both directions, in every theme",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func draws(family: Theme.Family, direction: LayoutDirection) throws {
        // Narrower than the frame, which leaves room at its sides for the card's shadow where the theme raises cards.
        let card = SecurityCodeCard(code: Self.code, payload: "pairing", status: .changed) {} onMarkVerified: {}
            .frame(width: 300)
        try ComponentDirection.expectDraws(card, width: 340, height: 760, family: family, direction: direction)
    }

    @Test(
        "In Hindi, Tamil or Telugu it draws inside a narrow phone, its warning and buttons, at the largest size too",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        let card = SecurityCodeCard(code: Self.code, payload: "pairing", status: .changed) {} onMarkVerified: {}
            .environment(\.locale, Locale(identifier: sample.language))
        try ComponentScripts.expectInside(card, textSize: textSize, width: ComponentScripts.narrowWidth)
    }

    @Test("Its tokens set the code's groups and its space, over the theme's; a group is never empty")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        let standard = SecurityCodeCardTokens()
        #expect(standard.resolvedGroupLength == 5)
        #expect(standard.spacing(in: theme) == theme.spacing.medium)
        #expect(SecurityCodeCardTokens(groupLength: 0).resolvedGroupLength == 1)
        let custom = standard.overridden(by: SecurityCodeCardTokens(groupLength: 4))
        #expect(custom.resolvedGroupLength == 4)
        let components = Theme.Components(securityCodeCard: custom)
        #expect(Theme.Components().names(differingFrom: components) == ["securityCodeCard"])
    }
}
