import SwiftUI

/// A button's allowance at its corner: how many are left, or an infinity symbol where they're unlimited.
struct SwipeActionQuotaBadge: View {
    let quota: Quota
    let tone: Tone

    var body: some View {
        if let remaining = quota.shownRemaining {
            Badge(count: remaining, tone: tone)
        } else {
            Badge(systemImage: SwipeActionBarLook.unlimitedSymbol, tone: tone)
        }
    }
}

/// What a swipe action bar shows of its buttons' allowances, what VoiceOver hears of an unlimited one, and which
/// changes of band it writes: pure value code, which writes only what its caller passes it.
extension SwipeActionBarLook {
    /// The symbol of an unlimited allowance.
    static let unlimitedSymbol = "infinity"

    /// "Unlimited": VoiceOver's value for a button whose allowance has no limit.
    static var unlimitedWords: LocalizedStringResource {
        LocalizedStringResource(
            "Unlimited",
            bundle: #bundle,
            comment: """
                VoiceOver's value for a button under a card people swipe through, such as Boost, that people can use \
                as often as they like: there's no limit on it.
                """
        )
    }

    /// The band of each button's allowance, by kind, in order, for the buttons the app counts: what the bar watches to
    /// write the changes.
    static func quotaBands(_ actions: [SwipeActionBar.Action]) -> [QuotaState] {
        actions.compactMap { action in action.quota.map { QuotaState(kind: action.kind, band: $0.band) } }
    }

    /// The band of one button's allowance.
    struct QuotaState: Equatable {
        let kind: SwipeActionBar.Kind
        let band: Quota.Band
    }

    /// The buttons whose allowance is in another band in `bands` than in `previous`, and the counted buttons added;
    /// none for buttons removed, or no longer counted.
    static func changes(from previous: [QuotaState], to bands: [QuotaState]) -> [QuotaState] {
        let before = Dictionary(previous.map { ($0.kind, $0.band) }) { first, _ in first }
        return bands.filter { before[$0.kind] != $0.band }
    }
}
