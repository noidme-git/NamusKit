import NamusKitTrust
import NamusKitTrustUI
import NamusKitUI
import SwiftUI
import Testing

/// The one status a name shows from trust: an operator is official, a new account is new unless it's the person using
/// the app's or an operator's, and the app's own highlight shows each, so the kit adds no words.
struct TrustHighlightTests {
    @Test("An operator is official, whether or not their account is new", arguments: [false, true])
    func operatorIsOfficial(isNewAccount: Bool) {
        let assessment = TrustAssessment(standing: .operator, isNewAccount: isNewAccount)

        #expect(assessment.highlight == .official)
    }

    @Test(
        "A new account of anyone but the person using the app or an operator is new",
        arguments: [TrustAssessment.Standing.known, .checked, .unknown]
    )
    func newAccountIsNew(standing: TrustAssessment.Standing) {
        let assessment = TrustAssessment(standing: standing, isNewAccount: true)

        #expect(assessment.highlight == .newAccount)
    }

    @Test("The person using the app has no highlight, even on a new account", arguments: [false, true])
    func meHasNone(isNewAccount: Bool) {
        let assessment = TrustAssessment(standing: .me, isNewAccount: isNewAccount)

        #expect(assessment.highlight == nil)
    }

    @Test(
        "An account that isn't new has no highlight but an operator's",
        arguments: [TrustAssessment.Standing.known, .checked, .unknown]
    )
    func oldAccountHasNone(standing: TrustAssessment.Standing) {
        let assessment = TrustAssessment(standing: standing, isNewAccount: false)

        #expect(assessment.highlight == nil)
    }

    @Test("Each status shows as the app's own highlight for it, words, symbol and tone")
    func appShowsEach() {
        let official = Highlight(Text(verbatim: "Runs the service"), systemImage: "checkmark.shield.fill")
        let newAccount = Highlight(Text(verbatim: "Joined this week"), systemImage: "sparkles", tone: .warning)

        #expect(Highlight(.official, official: official, newAccount: newAccount) == official)
        #expect(Highlight(.newAccount, official: official, newAccount: newAccount) == newAccount)
    }
}
