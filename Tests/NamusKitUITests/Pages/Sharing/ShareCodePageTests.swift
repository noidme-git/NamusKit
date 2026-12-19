import Foundation
import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// The share-code page: the person's own code and a group's, each holding a link of its own on a domain kept for
/// examples; a reset that makes a new link, never one used before, and only of the person's own; what each state writes
/// (never a link, a token or a name); and its drawing in both directions and at the largest text size.
@MainActor
struct ShareCodePageTests {
    /// What a log must never hold: every link and token the states show, before and after a reset, the domain, and
    /// whose code it is.
    private static var hidden: [String] {
        var reset = InviteCode(.linkReset)
        reset.reset()
        let codes = ShareCodeState.allCases.map(InviteCode.init) + [reset]
        return codes.flatMap { [$0.link, $0.token] }
            + [InviteCode.host, ProfileDraft.Fields().name]
            + SampleChats.groups.map(\.name)
    }

    @Test("Each state's code holds a link of its own, on the domain kept for examples; only the person's own resets")
    func states() {
        let codes = ShareCodeState.allCases.map(InviteCode.init)
        #expect(Set(codes.map(\.link)).count == codes.count)
        #expect(codes.allSatisfy { $0.link.hasPrefix("https://\(InviteCode.host)/") })
        #expect(codes.allSatisfy { $0.link.hasSuffix("/\($0.token)") })
        #expect(codes.map(\.canReset) == [true, true, false])
        #expect(codes.map(\.wasReset) == [false, true, false])
        #expect(codes.map(\.owner) == [.person, .person, .group(SampleChats.group("g201"))])
    }

    @Test("A reset makes a new link, never one used before, and the state after a reset is the code reset once")
    func reset() {
        var code = InviteCode(.yourCode)
        var links = [code.link]
        for _ in 1...5 {
            code.reset()
            #expect(!links.contains(code.link))
            links.append(code.link)
        }
        #expect(code.wasReset)
        var once = InviteCode(.yourCode)
        once.reset()
        #expect(once == InviteCode(.linkReset))
    }

    @Test("A group's link is reset only by its admins, so the person's reset leaves the group's link as it was")
    func groupReset() {
        var code = InviteCode(.groupInvite)
        let link = code.link
        code.reset()
        #expect(code.link == link)
        #expect(!code.wasReset)
    }

    @Test("Each state writes that its screen shows, and nothing written carries a link, a token or a name",
          arguments: ShareCodeState.allCases)
    func written(state: ShareCodeState) {
        let entries = PageChecks.entries(of: NavigationStack { ShareCodePage(state: state) })
        let written = PageChecks.written(entries, in: ShareCodeTemplateEvents.category)
        #expect(written.first == LogCoverageTests.Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left",
          arguments: ShareCodeState.allCases)
    func draws(state: ShareCodeState) throws {
        try PageChecks.expectDraws(NavigationStack { ShareCodePage(state: state) })
    }

    @Test("At the largest text size the page still draws inside a phone's screen, in both directions",
          arguments: [ShareCodeState.yourCode, .linkReset])
    func largestText(state: ShareCodeState) throws {
        try PageChecks.expectDraws(
            NavigationStack { ShareCodePage(state: state) }.environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container, the name as a heading, and the code by its label")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ShareCodePage(state: .yourCode).frame(width: PageChecks.width, height: PageChecks.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(ViewAccessibility(traits: .isHeader)))
        #expect(applied.contains(
            QRCodeImage.accessibility(label: Text(verbatim: "Your code"), outcome: nil, isCopyable: true)
        ))
    }
}
