import NamusKitCore
import SwiftUI

/// An offer's words: what it gives, more about it, the last day it can be used, whether it applies to the order, and
/// whether the app couldn't do what was last asked of it. One that ended draws its title in the palette's quieter text
/// colour, as its other words already are, never faded, so each keeps its contrast; its badge says it ended.
struct PromotionWords: View {
    /// The offer.
    let promotion: Promotion
    /// Whether the app couldn't do what was last asked of the offer.
    let hasFailed: Bool

    @Environment(\.resolvedTheme) private var theme
    @Environment(\.locale) private var locale
    @Environment(\.calendar) private var calendar
    @Environment(\.timeZone) private var timeZone

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.xxSmall) {
            promotion.title
                .textLook(PromotionListLook.titleLook(isEnded: PromotionListLook.isEnded(promotion.status)))
                .fixedSize(horizontal: false, vertical: true)
            if let detail = promotion.detail {
                detail
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let validUntil = promotion.validUntil {
                Text(PromotionListLook.validTillWords(validUntil, style: validity))
                    .textRole(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            status
            if hasFailed {
                Text(KitWords.couldNotDoThat)
                    .textRole(.danger)
                    .fixedSize(horizontal: false, vertical: true)
                    .viewAccessibility(PromotionListLook.failureAccessibility)
            }
        }
    }

    /// How the day the offer is valid till shows: in the person's language, calendar and time zone.
    private var validity: Date.FormatStyle {
        PromotionListLook.validityStyle(locale: locale, calendar: calendar, timeZone: timeZone)
    }

    /// What the offer says of its status: "Applied", the app's reason with or without its progress, or, in a neutral
    /// badge, "Used" or "Expired".
    @ViewBuilder private var status: some View {
        switch (PromotionListLook.status(of: promotion.status), promotion.status) {
        case (.applied, _):
            Badge(Text(KitWords.applied), tone: .success)
        case (.used, _):
            Badge(Text(PromotionListLook.usedWords))
                .badgeProminence(.decreased)
        case (.expired, _):
            Badge(Text(PromotionListLook.expiredWords))
                .badgeProminence(.decreased)
        case (.threshold(let progress), .ineligible(let reason, _)):
            ThresholdNote(reason, progress: progress)
        case (.reason, .ineligible(let reason, _)):
            reason
                .textRole(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        default:
            EmptyView()
        }
    }
}
