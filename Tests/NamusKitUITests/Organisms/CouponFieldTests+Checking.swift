import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A coupon field's check, drawn as a person uses it: Apply runs the app's `apply`, and the status the app sets shows
/// through its checked field; an apply runs to its end, even where the field goes as the code applies.
extension CouponFieldTests {
    @Test("Apply runs the app's apply with the code, trimmed; the refusal it sets is shown, told, played and written")
    func refused() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let cart = CouponCart(code: " OLD50 ") { cart in cart.status = .rejected(.expired) }
        let drawn = DrawnAccessibility(CouponCartView(cart: cart, heard: heard).log(log.log))
        let reason = ViewAccessibility.reading(.given(Text(CouponFieldLook.words(for: .expired))))
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        await CheckedFieldTests.settle(drawn) { drawn.applied.contains(reason) }
        #expect(cart.applied == ["OLD50"])
        #expect(drawn.applied.contains(reason), "the kit's words for the reason, under the field")
        #expect(heard.words == ["In progress", "This code has expired"])
        #expect(drawn.playedHaptics == [.warning], "a checked field's warning haptic")
        #expect(Self.written(in: log, under: CheckedFieldEvents.category) == [
            Written(.info, "submitted"),
            Written(.warning, "rejected reason=unavailable by=check")
        ])
        let own = Self.written(in: log, under: CouponFieldEvents.category)
        #expect(own == [Written(.warning, "rejected reason=expired")])
        #expect(log.sink.entries.allSatisfy { !$0.message.contains("OLD50") })
    }

    @Test("An apply that throws says \"Couldn't apply the code\", announced, and its field writes it at error")
    func failed() async throws {
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        let cart = CouponCart(code: "SAVE10") { _ in throw CouponCheckFailure.offline }
        let drawn = DrawnAccessibility(CouponCartView(cart: cart, heard: heard).log(log.log))
        let failure = ViewAccessibility.reading(.kit(CouponFieldLook.failedWords))
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        await CheckedFieldTests.settle(drawn) { drawn.applied.contains(failure) }
        #expect(drawn.applied.contains(failure))
        #expect(heard.words == ["In progress", "Couldn't apply the code"])
        #expect(drawn.playedHaptics.isEmpty, "a failure is no refusal")
        let field = log.sink.entries.filter { $0.category == CheckedFieldEvents.category }
        #expect(field.last?.message == "failed error=CouponCheckFailure.offline")
    }

    @Test("A code that applies shows with Remove, and \"Code applied\" is announced; the apply runs to its end")
    func applied() async throws {
        let gate = LoadGate()
        let heard = HeardAnnouncements()
        let log = ComponentLog()
        // The app sets the status, then goes on with its own work, as saving the cart: the field goes meanwhile.
        let cart = CouponCart(code: "SAVE10") { cart in
            cart.status = .applied()
            await gate.load()
        }
        let drawn = DrawnAccessibility(CouponCartView(cart: cart, heard: heard).log(log.log))
        let code = CouponFieldLook.appliedAccessibility(code: "SAVE10", label: nil)
        try drawn.activate { $0 == CheckedFieldLook.actionAccessibility(isChecking: false) }
        await CheckedFieldTests.settle(drawn) { drawn.applied.contains(code) }
        #expect(drawn.applied.contains(code), "the code applied, with Remove")
        gate.open()
        await CheckedFieldTests.settle(drawn) { gate.finished == 1 }
        #expect(gate.finished == 1)
        #expect(gate.cancelled == 0, "never cut off as the field gave way to the code")
        #expect(heard.words == ["In progress", "Code applied"])
        #expect(Self.written(in: log, under: CouponFieldEvents.category) == [Written(.debug, "applied")])
    }

    @Test("A refusal the app sets in place of an applied code, with no Apply, shows and is told once, never played")
    func refusedAfterApplied() async {
        let heard = HeardAnnouncements()
        let cart = CouponCart(code: "SAVE10") { _ in }
        cart.status = .applied()
        let drawn = DrawnAccessibility(CouponCartView(cart: cart, heard: heard))
        #expect(drawn.applied.contains(CouponFieldLook.appliedAccessibility(code: "SAVE10", label: nil)))
        // The cart fell below the code's minimum.
        cart.status = .rejected(.notEligible)
        let reason = ViewAccessibility.reading(.given(Text(CouponFieldLook.words(for: .notEligible))))
        await CheckedFieldTests.settle(drawn) { drawn.applied.contains(reason) && !heard.words.isEmpty }
        // The settle window again, for a second telling to show itself.
        await CheckedFieldTests.settle(drawn) { false }
        #expect(drawn.applied.contains(reason), "the kit's words for the reason, under the field")
        #expect(heard.words == ["This code doesn't apply to this order"])
        #expect(drawn.playedHaptics.isEmpty, "no person submitted it")
    }

    @Test("The app's own words for a refusal in place of an applied code show in its line, never announced")
    func ownRefusalAfterApplied() async {
        let heard = HeardAnnouncements()
        let cart = CouponCart(code: "SAVE10") { _ in }
        cart.status = .applied()
        let drawn = DrawnAccessibility(CouponCartView(cart: cart, heard: heard))
        let words = Text(verbatim: "Add ₹200 more to use this code")
        cart.status = .rejected(.notEligible, message: words)
        let line = ViewAccessibility.reading(.given(words))
        await CheckedFieldTests.settle(drawn) { drawn.applied.contains(line) }
        await CheckedFieldTests.settle(drawn) { false }
        #expect(drawn.applied.contains(line))
        // VoiceOver goes to the line instead: the kit can't read the app's words back (CheckedFieldTests.tell).
        #expect(heard.words.isEmpty)
    }

    @Test("A field that appears with a refusal shows it as the screen's own, untold")
    func appearsRefused() async {
        let heard = HeardAnnouncements()
        let cart = CouponCart(code: "OLD50") { _ in }
        cart.status = .rejected(.expired)
        let drawn = DrawnAccessibility(CouponCartView(cart: cart, heard: heard))
        await CheckedFieldTests.settle(drawn) { false }
        #expect(drawn.applied.contains(.reading(.given(Text(CouponFieldLook.words(for: .expired))))))
        #expect(heard.words.isEmpty)
    }

    typealias Written = LogCoverageTests.Written

    /// What `log` holds under `category`.
    private static func written(in log: ComponentLog, under category: String) -> [Written] {
        log.sink.entries.filter { $0.category == category }.map(Written.init)
    }
}

/// An app's cart holding a coupon: the code typed, its status, and the codes it was asked to apply.
@MainActor
@Observable
private final class CouponCart {
    var code: String
    var status = CouponField.Status.unapplied
    private(set) var applied: [String] = []
    private let work: @MainActor (CouponCart) async throws -> Void

    /// A cart holding `code`, whose apply does `work`.
    init(code: String, work: @escaping @MainActor (CouponCart) async throws -> Void) {
        self.code = code
        self.work = work
    }

    /// Applies `code`, as an app's cart does.
    func apply(_ code: String) async throws {
        applied.append(code)
        try await work(self)
    }
}

/// The cart drawn: its coupon field, announcing to a test.
private struct CouponCartView: View {
    let cart: CouponCart
    let heard: HeardAnnouncements

    var body: some View {
        CouponField(
            code: Binding(get: { cart.code }, set: { cart.code = $0 }),
            status: cart.status
        ) { code in
            try await cart.apply(code)
        } remove: {
            cart.status = .unapplied
        }
        .environment(\.announcer, Announcer { heard.announce($0) })
        .environment(\.locale, CouponFieldTests.english)
        .frame(width: 360)
    }
}
