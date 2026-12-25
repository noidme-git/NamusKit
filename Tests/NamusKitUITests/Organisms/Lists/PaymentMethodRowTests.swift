import NamusKitUITesting
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct PaymentMethodRowTests {
    static let fee = Price(amount: 40, currencyCode: "INR")

    @Test("VoiceOver reads the row as one element, its name first; the logo is skipped, and the fee read in words")
    func words() throws {
        let logo = try ComponentDirection.probeImage(ComponentDirection.red)
        let row = PaymentMethodRow(
            String("Cash"),
            logo: logo,
            detail: Text(verbatim: "Pay when it arrives"),
            fee: Self.fee,
            badge: Text(verbatim: "Popular")
        )
        let applied = AppliedAccessibilityReading.values(in: row)
        #expect(applied.contains(ListRow<EmptyView, Text, EmptyView>.accessibility), "one element, as a list row is")
        #expect(applied.contains(.hidden), "the logo says nothing the name doesn't")
        #expect(applied.contains(PaymentMethodRowLook.feeAccessibility(Self.fee)))
        let fee = try #require(AccessibilityWords(PaymentMethodRowLook.feeAccessibility(Self.fee)).label)
        #expect(fee.contains("40") && fee.contains("fee") && fee.contains("rupees"), "\(fee)")
        #expect(String(localized: PaymentMethodRowLook.feeWords(Self.fee, style: PriceFormat.shownStyle(for: Self.fee)))
            .contains("fee"))
    }

    @Test("A fee of zero shows as no fee: the row neither draws nor reads one")
    func zeroFee() {
        let zero = Price(amount: 0, currencyCode: "INR")
        #expect(PaymentMethodRowLook.shownFee(zero) == nil)
        #expect(PaymentMethodRowLook.shownFee(Self.fee) == Self.fee)
        #expect(PaymentMethodRowLook.shownFee(nil) == nil)
        let applied = AppliedAccessibilityReading.values(in: PaymentMethodRow(String("Bank app"), fee: zero))
        #expect(!applied.contains(PaymentMethodRowLook.feeAccessibility(zero)), "no \"0 Indian rupees fee\"")
        #expect(applied.contains(ListRow<EmptyView, Text, EmptyView>.accessibility), "the row itself still reads")
    }

    @Test("In a choice group, the row is the content of a button heard as selected while it's chosen")
    func inChoiceGroup() {
        struct Method: Identifiable {
            let id: String
        }
        let group = ChoiceGroup(String("Pay with"), options: [Method(id: "bank")], selection: .constant("bank")) { _ in
            PaymentMethodRow(String("Bank app"))
        }
        let applied = AppliedAccessibilityReading.values(in: group)
        #expect(applied.contains(ChoiceRowLook.accessibility(isSelected: true, index: 0, isTakingTaps: true)))
        #expect(applied.contains(ListRow<EmptyView, Text, EmptyView>.accessibility))
    }

    @Test(
        "The logo leads and the badge trails, in every theme and direction",
        arguments: Theme.Family.allCases, ComponentDirection.directions
    )
    func rightToLeft(family: Theme.Family, direction: LayoutDirection) throws {
        let row = PaymentMethodRow(
            String("Bank app"),
            logo: try ComponentDirection.probeImage(ComponentDirection.red),
            badge: ComponentDirection.probe(ComponentDirection.blue)
        )
        .frame(width: 280)
        try ComponentDirection.expect(
            ComponentDirection.red,
            before: ComponentDirection.blue,
            in: row,
            family: family,
            direction: direction
        )
    }

    @Test(
        "A name and a detail in each script show whole, and the fee in the script's digits, inside the row",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scripts(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { title in
            PaymentMethodRow(title, fee: Self.fee)
        }
        try ComponentScripts.checkNarrowTitle(sample.title, textSize: textSize) { detail in
            PaymentMethodRow(Text(verbatim: "Bank app"), detail: detail)
        }
        // The words beside the logo, as ListRow's own digits test draws them: a row's title that meets its leading
        // edge is ListRow's to keep room for.
        let logo = try ComponentDirection.probeImage(ComponentDirection.red)
        try ComponentScripts.expectNativeDigits(
            PaymentMethodRow(String(sample.label), logo: logo, fee: Self.fee),
            sample: sample,
            textSize: textSize,
            width: ComponentScripts.narrowWidth
        )
    }

    @Test(
        "A name with no logo, at the row's leading edge, shows whole in each script, a ListRow limit in Hindi on a Mac",
        arguments: ScriptSample.all, ScriptRenderingTests.textSizes
    )
    func scriptsWithoutLogo(sample: ScriptSample, textSize: DynamicTypeSize) throws {
        try withKnownIssue("""
            ListRow's limit: a title that meets the row's leading edge has no room for the left side of a Devanagari \
            conjunct
            """) {
            try ComponentScripts.expectNativeDigits(
                PaymentMethodRow(String(sample.label), fee: Self.fee),
                sample: sample,
                textSize: textSize,
                width: ComponentScripts.narrowWidth
            )
        } when: {
            // iOS draws the conjunct inside the row at the default size, and keeps room at its sides as text grows.
            #if os(macOS)
            sample.language == ScriptSample.hindi.language
            #else
            false
            #endif
        }
    }

    @Test("Its logo's side and its badge's tone come from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(PaymentMethodRowTokens().logoSide(in: theme) == theme.sizes.controlSide(.large))
        #expect(PaymentMethodRowTokens().resolvedBadgeTone == .accent)
        let custom = PaymentMethodRowTokens(logoSide: 40, badgeTone: .success)
        #expect(custom.logoSide(in: theme) == Theme.Density.Grid.twoPoint.rounded(40 * theme.density.scale))
        #expect(custom.resolvedBadgeTone == .success)
    }
}
