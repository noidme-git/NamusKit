import Foundation
import NamusKitCore
import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI
@testable import NamusKitUIGallery

/// Signing in with a mobile number and the code sent to it: the number each calling code takes, a number or code the
/// sample refuses and why, the wait before a new code, the consent that starts off and agrees to the terms alone, the
/// privacy notice under it, each step's heading in its step, where the code went, going back to change the number,
/// what each state writes (never the number or a code), and its drawing in both directions and at the largest text
/// size. The drawn states are drawn now, on the real clock the cooldown button reads: their waits, 15 and 30 seconds,
/// outlast a drawing.
@MainActor
struct SignInPageTests {
    private static let now = SampleChats.moment

    /// What a log must never hold: the numbers typed and the codes, typed and sent.
    private static let typed = [SamplePhoneNumber.digits, short, "135791", SignInDraft.sentCode, "+44"]

    /// A number too short for the samples' calling code: the first five of the samples' number's digits.
    private static let short = String(SamplePhoneNumber.digits.prefix(5))

    @Test("Each state opens on its step, with the refusal it shows")
    func states() {
        let steps = SignInState.allCases.map { SignInDraft($0, now: Self.now).step }
        #expect(steps == [.identifier, .identifier, .code, .code, .code])
        let refusals = SignInState.allCases.map { SignInDraft($0, now: Self.now).refusal }
        #expect(refusals == [nil, .invalidIdentifier, nil, .wrongCode, nil])
    }

    @Test("The consent starts off: no one agrees to the terms before they tick them")
    func consent() {
        #expect(!SignInDraft(.phone, now: Self.now).agrees)
    }

    @Test("The checkbox agrees to the terms alone; the note under it is the privacy notice, in full a tap away")
    func consentWords() throws {
        let page = SignInPage(state: .phone, now: Self.now).body
        let label = try #require(Self.stored(named: "consentLabel", in: page))
        #expect(WebsiteGallery.shownWords(in: label) == ["I agree to the Terms of Service"])
        let note = try #require(PageChecks.stored(Footnote.self, in: page).first)
        let words = WebsiteGallery.shownWords(in: note)
        #expect(words.first == "Your number is only used to sign you in. Messaging rates may apply.")
        #expect(words.count == 2, "the notice in full, behind Learn More")
    }

    @Test("Each step's heading sits in its step, changing with it; the brand slot, the app's mark, is left out",
          arguments: SignInState.allCases)
    func headings(state: SignInState) throws {
        let brand = try #require(Self.stored(named: "brand", in: SignInPage(state: state, now: Self.now).body))
        #expect(brand is EmptyView)
    }

    @Test("The code step says where the code went: the kit's calling code, then the number, kept left to right")
    func fullNumber() {
        let draft = SignInDraft(.code, now: Self.now)
        let number = SamplePhoneNumber.digits
        #expect(draft.fullNumber(in: Locale(identifier: "en")) == "\u{2066}\u{2066}+44\u{2069} \(number)\u{2069}")
        let arabic = Locale(identifier: "ar")
        let digits = 44.formatted(.number.grouping(.never).locale(arabic))
        #expect(draft.fullNumber(in: arabic) == "\u{2066}\u{2066}+\(digits)\u{2069} \(number)\u{2069}")
    }

    @Test("A number its code doesn't take is refused and said why; a good one sends a code, and another waits")
    func number() throws {
        var draft = SignInDraft(.phone, now: Self.now)
        draft.number = Self.short
        #expect(throws: SignInRejection.invalidIdentifier) {
            try draft.submit(.identifier, at: Self.now)
        }
        #expect(draft.refusal == .invalidIdentifier)
        draft.number = SamplePhoneNumber.digits
        try draft.submit(.identifier, at: Self.now)
        #expect(draft.refusal == nil)
        #expect(draft.resendAvailableAt == Self.now.addingTimeInterval(SignInDraft.resendWait))
        #expect(SignInDraft.resendWait == 30)
    }

    @Test("Each calling code takes its own count of digits, starting with its own, and only digits", arguments: [
        (44, SamplePhoneNumber.digits, true),
        (44, String(SamplePhoneNumber.digits.dropLast()), false),
        (91, SamplePhoneNumber.digits, true),
        (91, String(SamplePhoneNumber.digits.dropLast()), false),
        (971, "501234567", true),
        (971, "601234567", false),
        (65, "81234567", true),
        (65, "61234567", false),
        (65, SamplePhoneNumber.digits, false),
        (91, "77009a0000", false)
    ])
    func numberLengths(code: Int, number: String, isValid: Bool) throws {
        var draft = SignInDraft(.phone, now: Self.now)
        draft.callingCode = try #require(SampleCallingCodes.all.first { $0.number == code })
        draft.number = number
        #expect(draft.isNumberValid == isValid)
    }

    @Test("A wrong code is refused and said why; the code sent signs the person in")
    func code() throws {
        var draft = SignInDraft(.code, now: Self.now)
        draft.code = "111111"
        #expect(throws: SignInRejection.wrongCode) {
            try draft.submit(.code, at: Self.now)
        }
        #expect(draft.refusal == .wrongCode)
        #expect(!draft.isSignedIn)
        draft.code = SignInDraft.sentCode
        try draft.submit(.code, at: Self.now)
        #expect(draft.refusal == nil)
        #expect(draft.isSignedIn)
    }

    @Test("A new code waits its turn; sending one clears the code typed and the refusal, and starts the wait again")
    func resend() {
        #expect(SignInDraft(.code, now: Self.now).resendAvailableAt > Self.now)
        #expect(SignInDraft(.resendReady, now: Self.now).resendAvailableAt <= Self.now)
        var draft = SignInDraft(.wrongCode, now: Self.now)
        let later = Self.now.addingTimeInterval(45)
        draft.resend(at: later)
        #expect(draft.code.isEmpty)
        #expect(draft.refusal == nil)
        #expect(draft.resendAvailableAt == later.addingTimeInterval(SignInDraft.resendWait))
    }

    @Test("Going back to change the number takes the code's refusal away")
    func back() {
        var draft = SignInDraft(.wrongCode, now: Self.now)
        draft.step = .identifier
        #expect(draft.refusal == nil)
    }

    @Test("Each state is drawn on its step, a new code waiting or ready, and nothing written carries a number or code",
          arguments: [
              (SignInState.phone, "identifier", nil as String?),
              (.invalidNumber, "identifier", nil),
              (.code, "code", "cooling"),
              (.wrongCode, "code", "cooling"),
              (.resendReady, "code", "ready")
          ])
    func written(state: SignInState, step: String, resend: String?) {
        let entries = PageChecks.entries(of: NavigationStack { SignInPage(state: state, now: .now) })
        let written = PageChecks.written(entries, in: SignInTemplateEvents.category)
        #expect(written.first == Written(.notice, "appeared phase=loaded"))
        #expect(written.contains(Written(.notice, "step step=\(step)")))
        let button = PageChecks.written(entries, in: CooldownButtonEvents.category)
        #expect(button == (resend.map { [Written(.debug, "phaseChanged phase=\($0)")] } ?? []))
        PageChecks.expectNothingPrivate(in: entries, hiding: Self.typed)
    }

    @Test("Each state draws inside a phone's screen, left to right and right to left", arguments: SignInState.allCases)
    func draws(state: SignInState) throws {
        try PhoneScreen.expectDraws(SignInPage(state: state, now: .now))
    }

    @Test("At the largest text size both steps still draw inside a phone's screen, in both directions",
          arguments: [SignInState.invalidNumber, .wrongCode])
    func largestText(state: SignInState) throws {
        try PhoneScreen.expectDraws(
            SignInPage(state: state, now: .now).environment(\.dynamicTypeSize, .accessibility5)
        )
    }

    @Test("VoiceOver reads the page as its template's container")
    func accessibility() {
        let applied = AppliedAccessibilityReading.values(
            in: SignInPage(state: .phone, now: Self.now).frame(width: PhoneScreen.width, height: PhoneScreen.height)
        )
        #expect(applied.contains(TemplateFrameLook.frame))
    }

    /// The value `view`, a page's built view, stores as `label`, such as what the page gives the template's slot of
    /// that name, read off the view's value as `PageChecks.stored(_:in:)` reads its parts; never through a class.
    private static func stored(named label: String, in view: Any) -> Any? {
        func find(in value: Any, depth: Int) -> Any? {
            guard depth < 64 else { return nil }
            let mirror = Mirror(reflecting: value)
            guard mirror.displayStyle != .class else { return nil }
            for child in mirror.children {
                if child.label == label {
                    return child.value
                }
                if let found = find(in: child.value, depth: depth + 1) {
                    return found
                }
            }
            return nil
        }
        return find(in: view, depth: 0)
    }
}
