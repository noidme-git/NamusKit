import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

@MainActor
struct DeliveryCheckTests {
    typealias Written = LogCoverageTests.Written

    /// A postal code the tests check, which no entry may hold.
    static let code = "560001"
    /// Tomorrow to the day after, from a fixed moment.
    static let arrival = Date(timeIntervalSince1970: 1_796_000_000)...Date(timeIntervalSince1970: 1_796_172_800)
    /// Delivered free in two days, paid for on delivery.
    static let deliverable = DeliveryEstimate(
        isDeliverable: true,
        arrival: arrival,
        fee: Price(amount: 0, currencyCode: "INR"),
        acceptsPaymentOnDelivery: true
    )
    /// Not delivered here, with the app's reason.
    static let notDeliverable = DeliveryEstimate(isDeliverable: false, notes: [Text(verbatim: "Outside our area")])

    /// A check that fails as a network would.
    struct Offline: Error {}

    @Test("Check with an empty code does nothing; an invalid one warns and says why; a valid one starts checking")
    func tapCheck() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = DeliveryCheckEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        let english = Locale(identifier: "en")
        func tap(_ code: String) -> DeliveryCheckLook.Start {
            DeliveryCheckLook.tapCheck(
                code: code,
                isValid: { $0.count == 6 && $0.allSatisfy(\.isNumber) },
                events: events,
                locale: english,
                announcer: announcer
            )
        }
        #expect(tap("  ") == .nothing)
        #expect(tap("56") == .invalid)
        #expect(tap(" \(Self.code) ") == .checking("560001"), "trimmed")
        #expect(log.written == [
            Written(.warning, "invalidFormat"),
            Written(.info, "checkTapped"),
            Written(.debug, "checking")
        ])
        #expect(heard.words == ["Enter a valid postal code", "In progress"])
        #expect(!log.written.contains { $0.message.contains(Self.code) })
    }

    @Test("A check that throws is written at error and announced; one cancelled, as the view goes, is neither")
    func run() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = DeliveryCheckEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        let english = Locale(identifier: "en")
        let checked = HeldValue<[String]>([])
        let succeeded = await DeliveryCheckLook.run(
            { checked.value.append($0) },
            code: Self.code,
            events: events,
            locale: english,
            announcer: announcer
        )
        #expect(succeeded == .finished)
        #expect(checked.value == [Self.code])
        let failed = await DeliveryCheckLook.run(
            { _ in throw Offline() },
            code: Self.code,
            events: events,
            locale: english,
            announcer: announcer
        )
        #expect(failed == .failed)
        let cancelled = await DeliveryCheckLook.run(
            { _ in throw CancellationError() },
            code: Self.code,
            events: events,
            locale: english,
            announcer: announcer
        )
        #expect(cancelled == .cancelled)
        #expect(log.written.map(\.level) == [.error])
        #expect(log.written.first?.message.hasPrefix("checkFailed error=") == true)
        #expect(heard.words == ["Couldn't check delivery. Try again."])
        #expect(!log.written.contains { $0.message.contains(Self.code) })
    }

    /// A check that awaits a URL session throws `URLError(.cancelled)` when the person leaves the page mid-check.
    @Test("A check cancelled with the view's task, as a URL session reports it, is neither written nor announced")
    func cancelledByURLSession() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = DeliveryCheckEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        let check = Task { @MainActor in
            await DeliveryCheckLook.run(
                { _ in throw URLError(.cancelled) },
                code: Self.code,
                events: events,
                locale: Locale(identifier: "en"),
                announcer: announcer
            )
        }
        check.cancel()
        #expect(await check.value == .cancelled)
        #expect(log.written.isEmpty)
        #expect(heard.words.isEmpty)
    }

    @Test("An outcome is written with whether it delivers and takes payment on delivery, and announced")
    func tell() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = DeliveryCheckEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        let english = Locale(identifier: "en")
        DeliveryCheckLook.tell(Self.deliverable, events: events, locale: english, announcer: announcer)
        DeliveryCheckLook.tell(Self.notDeliverable, events: events, locale: english, announcer: announcer)
        DeliveryCheckLook.change(events: events)
        #expect(log.written == [
            Written(.info, "result deliverable=true payOnDelivery=true"),
            Written(.info, "result deliverable=false payOnDelivery=false"),
            Written(.info, "changeTapped")
        ])
        #expect(heard.words == ["Delivery available", "Delivery not available here"])
    }

    @Test("A deliverable estimate shows the facts the app gives: arrival, fee and payment on delivery; none otherwise")
    func facts() {
        #expect(DeliveryCheckLook.facts(of: Self.deliverable) == [
            .arrival(Self.arrival),
            .fee(Price(amount: 0, currencyCode: "INR")),
            .payOnDelivery(true)
        ])
        var dateless = Self.deliverable
        dateless.arrival = nil
        dateless.fee = nil
        #expect(DeliveryCheckLook.facts(of: dateless) == [.payOnDelivery(true)])
        #expect(DeliveryCheckLook.facts(of: Self.notDeliverable).isEmpty)
    }

    @Test("Drawn, a delivery fee reads in words, by the price's rule; a free one reads Free, as it shows")
    func feeWords() {
        let fee = Price(amount: 40, currencyCode: "INR")
        var paid = Self.deliverable
        paid.fee = fee
        let applied = AppliedAccessibilityReading.values(
            in: DeliveryCheck(postalCode: .constant(Self.code), estimate: paid) { _ in }.frame(width: 360)
        )
        #expect(applied.contains(PriceFormat.amountAccessibility(fee)))
        let free = AppliedAccessibilityReading.values(
            in: DeliveryCheck(postalCode: .constant(Self.code), estimate: Self.deliverable) { _ in }.frame(width: 360)
        )
        #expect(!free.contains(PriceFormat.amountAccessibility(Price(amount: 0, currencyCode: "INR"))))
    }

    @Test("Drawn, a check that ends with an estimate announces it, even the same one again")
    func announcesOutcome() {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        func check(_ estimate: DeliveryEstimate?) -> some View {
            DeliveryCheck(postalCode: .constant(Self.code), estimate: estimate) { _ in }
                .environment(\.announcer, Announcer { heard.announce($0) })
                .environment(\.locale, Locale(identifier: "en"))
                .frame(width: 360)
                .log(log.log)
        }
        let stage = Stage(check(nil))
        stage.show(check(Self.deliverable))
        #expect(heard.words == ["Delivery available"])
        let own = log.sink.entries.filter { $0.category == DeliveryCheckEvents.category }.map(Written.init)
        #expect(own == [Written(.info, "result deliverable=true payOnDelivery=true")])
    }

    @Test("Its words are the kit's")
    func words() {
        #expect(String(localized: DeliveryCheckLook.postalCodeWords) == "Postal code")
        #expect(String(localized: DeliveryCheckLook.checkWords) == "Check")
        #expect(String(localized: DeliveryCheckLook.changeWords) == "Change")
        #expect(String(localized: DeliveryCheckLook.invalidWords) == "Enter a valid postal code")
        #expect(String(localized: DeliveryCheckLook.failedWords) == "Couldn't check delivery. Try again.")
        #expect(String(localized: DeliveryCheckLook.availableWords) == "Delivery available")
        #expect(String(localized: DeliveryCheckLook.unavailableWords) == "Delivery not available here")
        #expect(String(localized: DeliveryCheckLook.arrivesWords) == "Arrives")
        #expect(String(localized: DeliveryCheckLook.feeWords) == "Delivery fee")
        #expect(String(localized: DeliveryCheckLook.payOnDeliveryWords) == "Pay on delivery")
        #expect(String(localized: DeliveryCheckLook.deliverTo(Self.code)) == "Deliver to 560001")
    }

    @Test(
        "The app's notes start at the leading edge, in every theme",
        arguments: ComponentDirection.directions
    )
    func rightToLeft(direction: LayoutDirection) throws {
        let estimate = DeliveryEstimate(isDeliverable: false, notes: [ComponentDirection.probe(ComponentDirection.red)])
        for family in [Theme.Family.solid, .outlined] {
            try ComponentDirection.expect(
                ComponentDirection.red,
                isLeading: true,
                in: DeliveryCheck(postalCode: .constant(Self.code), estimate: estimate) { _ in }.frame(width: 360),
                family: family,
                direction: direction
            )
        }
    }

    @Test("Its spacing comes from its tokens, over the theme's")
    func tokens() {
        let theme = ResolvedTheme(theme: .solid, settings: .standard)
        #expect(DeliveryCheckMetrics(DeliveryCheckTokens(), in: theme).spacing == theme.spacing.small)
        #expect(DeliveryCheckMetrics(DeliveryCheckTokens(spacing: 10), in: theme).spacing
            == TokenSafety.length((10 * theme.density.scale).rounded()))
    }
}
