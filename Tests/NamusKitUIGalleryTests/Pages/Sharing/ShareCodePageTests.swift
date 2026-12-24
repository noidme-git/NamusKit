import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// The share-code page: the person's own code and a group's, each holding a link of its own on a domain kept for
/// examples, and each called one name; a reset that makes a new link, never one used before, and only of the person's
/// own, which alone offers one; the scanner under the button's words; what each state writes (never a link, a token or
/// a name); and its drawing in both directions and at the largest text size.
@MainActor
struct ShareCodePageTests {
    /// What a log must never hold: every link and token the states show, before and after a reset, the domain, and
    /// whose code it is.
    private static var hidden: [String] {
        let codes = ShareCodeState.allCases.map(InviteCode.init)
        return codes.flatMap { [$0.link.absoluteString, $0.token] }
            + [InviteCode.host, ProfileDraft.Fields().name]
            + SampleChats.groups.map(\.name)
    }

    @Test("Each state's code holds a link of its own, on the domain kept for examples; only the person's own resets")
    func states() {
        let codes = ShareCodeState.allCases.map(InviteCode.init)
        #expect(Set(codes.map(\.link)).count == codes.count)
        #expect(codes.allSatisfy { $0.link.scheme == "https" && $0.link.host() == InviteCode.host })
        #expect(codes.map { Array($0.link.pathComponents.dropLast()) } == [["/", "add"], ["/", "add"], ["/", "join"]])
        #expect(codes.allSatisfy { $0.link.lastPathComponent == $0.token })
        #expect(codes.allSatisfy { $0.link.absoluteString == "https://\(InviteCode.host)\($0.link.path())" })
        #expect(codes.map(\.canReset) == [true, true, false])
        #expect(codes.map(\.wasReset) == [false, true, false])
        #expect(codes.map(\.owner) == [.person, .person, .group(SampleChats.group("g201"))])
    }

    /// A token was a count run through a fixed sum, so one link gave away every other, a group's too.
    @Test("Each state's token stands for the server's: 128 bits or more, written in a link's letters and digits")
    func tokens() {
        let tokens = ShareCodeState.allCases.map { InviteCode($0).token }
        #expect(tokens.allSatisfy { $0.count >= Self.tokenLength && $0.allSatisfy(Self.isLinkCharacter) })
        #expect(Set(tokens).count == tokens.count)
    }

    /// The letters a 128-bit token takes in base 64 for links, the fewest that hold it.
    private static let tokenLength = 22

    /// Whether `character` is one base 64 for links writes: a letter, a digit, a hyphen or an underscore.
    private static func isLinkCharacter(_ character: Character) -> Bool {
        character.isASCII && (character.isLetter || character.isNumber || character == "-" || character == "_")
    }

    @Test("A reset makes a new link, never one used before, and the state after a reset is the code reset once")
    func reset() {
        var code = InviteCode(.yourCode)
        var links = [code.link]
        for _ in 1...5 {
            code.reset(to: InviteCode.issueToken())
            #expect(!links.contains(code.link))
            links.append(code.link)
        }
        #expect(code.wasReset)
        var once = InviteCode(.yourCode)
        once.reset(to: InviteCode(.linkReset).token)
        #expect(once == InviteCode(.linkReset))
    }

    @Test("A reset puts the token the server issued in the link")
    func resetTakesIssuedToken() {
        var code = InviteCode(.yourCode)
        code.reset(to: "Qw7Er2Ty9Ui4Op1As6Df3g")
        #expect(code.token == "Qw7Er2Ty9Ui4Op1As6Df3g")
        #expect(code.link.lastPathComponent == code.token)
    }

    @Test("The sample's stand-in for the server issues 128 random bits at each reset, in a link's letters and digits")
    func issuedTokens() {
        let tokens = (1...20).map { _ in InviteCode.issueToken() }
        #expect(tokens.allSatisfy { $0.count == Self.tokenLength && $0.allSatisfy(Self.isLinkCharacter) })
        #expect(Set(tokens).count == tokens.count)
    }

    @Test("A group's link is reset only by its admins, so the person's reset leaves the group's link as it was")
    func groupReset() {
        var code = InviteCode(.groupInvite)
        let link = code.link
        code.reset(to: InviteCode.issueToken())
        #expect(code.link == link)
        #expect(!code.wasReset)
    }

    /// The screen called a group's code "Group link", its label "Group code"; the scan button said "Scan a Code", the
    /// scanner it opened "Scan a code". The screen's title and the code's label are now both the code's name.
    @Test("Each code is called one name, its screen's title and its label; the scanner is titled as its button says")
    func names() {
        #expect(ShareCodeState.allCases.map { InviteCode($0).name } == ["Your code", "Your code", "Group code"])
        let group = WebsiteGallery.shownWords(in: ShareCodePage(state: .groupInvite).body)
        #expect(group.contains(InviteCode(.groupInvite).name))
        #expect(group.contains(ShareCodePage.scanTitle))
        #expect(ShareCodePage.scanner.title == ShareCodePage.scanTitle)
    }

    /// Nothing checked that a group's code, which only its admins may reset, offers no reset.
    @Test("The person's own code offers Reset Link and runs it; a group's offers neither")
    func resetOffered() {
        let own = ShareCodePage(state: .yourCode).body
        #expect(WebsiteGallery.shownWords(in: own).contains("Reset Link"))
        #expect(PageChecks.holds("reset", in: own))
        let group = ShareCodePage(state: .groupInvite).body
        #expect(!WebsiteGallery.shownWords(in: group).contains("Reset Link"))
        #expect(!PageChecks.holds("reset", in: group))
    }

    @Test("The scanner's stand-in draws inside a phone's screen, in both directions")
    func scanner() throws {
        try PhoneScreen.expectDraws(ShareCodePage.scanner)
    }

    @Test("Each state writes that its screen shows, and nothing written carries a link, a token or a name",
          arguments: ShareCodeState.allCases)
    func written(state: ShareCodeState) {
        let entries = PageChecks.entries(of: NavigationStack { ShareCodePage(state: state) })
        let written = PageChecks.written(entries, in: ShareCodeTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.hidden)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left",
          arguments: ShareCodeState.allCases)
    func draws(state: ShareCodeState) throws {
        try PhoneScreen.expectDraws(NavigationStack { ShareCodePage(state: state) })
    }

    @Test("At the largest text size the page still draws inside a phone's screen, in both directions",
          arguments: [ShareCodeState.yourCode, .linkReset])
    func largestText(state: ShareCodeState) throws {
        try PhoneScreen.expectDraws(
            NavigationStack { ShareCodePage(state: state) }.environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container, the name as a heading, and the code by its label")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: ShareCodePage(state: .yourCode).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
        #expect(applied.contains(ViewAccessibility(traits: .isHeader)))
        #expect(applied.contains(
            QRCodeImage.accessibility(label: Text(verbatim: "Your code"), outcome: nil, isCopyable: true)
        ))
    }
}
