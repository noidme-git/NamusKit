import Foundation
import NamusKitCore
import NamusKitTrust
import NamusKitTrustUI
import NamusKitUI
import SwiftUI
import Testing

/// What was checked about a person, as the badges after their name show it: the kinds most issuers check as the kit's
/// own, a business and an issuer's own kinds as the app's, in the issuer's words, never as a seller, each once and in
/// one order, and no mark that had expired when the person was assessed.
struct VerificationKindMarkTests {
    /// The symbol the app passes for the marks the kit has no kind of its own for.
    static let symbol = "checkmark.seal"
    /// The person the marks are about.
    static let person = PersonID.sample("person-1")
    /// The issuer of every mark, the service's one operator.
    static let issuer = PersonID.sample("operator-1")
    /// The moment the person is assessed at: 15 January 2027, 08:00 UTC.
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    /// A mark of `kind` about ``person`` from ``issuer``, with the issuer's words `checked`, which expires at
    /// `expirationDate`.
    static func mark(
        _ kind: VerificationMark.Kind,
        _ checked: String = "Checked",
        id: String = "mark-1",
        expirationDate: Date? = nil
    ) -> VerificationMark {
        VerificationMark(
            id: .sample(id),
            kind: kind,
            checked: checked,
            subject: person,
            issuer: issuer,
            issuedDate: now.addingTimeInterval(-30 * 86_400),
            expirationDate: expirationDate
        )
    }

    // MARK: One mark

    @Test(
        "A kind most issuers check shows as the kit's own kind, in the kit's words",
        arguments: zip(
            [VerificationMark.Kind.phone, .email, .identity, .photo, .purchase],
            [VerificationKind.phone, .email, .identity, .photo, .purchase]
        )
    )
    func kitKinds(kind: VerificationMark.Kind, shown: VerificationKind) {
        #expect(VerificationKind(Self.mark(kind, "The issuer's words"), systemImage: Self.symbol) == shown)
    }

    @Test("A business's mark is the app's own kind, in the issuer's words as they are, with the app's symbol")
    func business() {
        let shown = VerificationKind(Self.mark(.business, "Business details checked"), systemImage: "building.2")

        #expect(shown == .custom(
            id: "business",
            title: Text(verbatim: "Business details checked"),
            systemImage: "building.2"
        ))
    }

    @Test("An issuer's own kind is the app's own kind by its name, never one of the kit's, whatever its name")
    func issuersOwnKind() {
        let shown = VerificationKind(Self.mark(.custom("phone"), "Phone answered twice"), systemImage: Self.symbol)

        #expect(shown == .custom(
            id: "custom:phone",
            title: Text(verbatim: "Phone answered twice"),
            systemImage: Self.symbol
        ))
        #expect(shown != .phone)
    }

    @Test(
        "No mark shows as a seller, whatever its kind",
        arguments: [
            VerificationMark.Kind.phone, .email, .identity, .business, .photo, .purchase, .custom("seller")
        ]
    )
    func neverSeller(kind: VerificationMark.Kind) {
        let shown = VerificationKind(Self.mark(kind, "Seller checked"), systemImage: Self.symbol)

        #expect(shown != .seller)
        #expect(shown.id != VerificationKind.seller.id)
    }

    // MARK: An assessment's marks

    @Test("Each kind of mark shows once, the first of its kind, in the kinds' order, then the issuers' own by name")
    func onceInOrder() {
        let assessment = TrustAssessment(standing: .checked, marks: [
            Self.mark(.purchase),
            Self.mark(.custom("zeta"), "Zeta checked"),
            Self.mark(.phone, "Phone number checked", id: "mark-2"),
            Self.mark(.business, "Business details checked"),
            Self.mark(.email),
            Self.mark(.custom("alpha"), "Alpha checked"),
            Self.mark(.identity),
            Self.mark(.photo),
            Self.mark(.phone, "Phone number checked again", id: "mark-3"),
            Self.mark(.business, "Trade papers checked", id: "mark-4")
        ])

        #expect(assessment.verificationKinds(systemImage: Self.symbol) == [
            .phone,
            .email,
            .identity,
            .custom(id: "business", title: Text(verbatim: "Business details checked"), systemImage: Self.symbol),
            .photo,
            .purchase,
            .custom(id: "custom:alpha", title: Text(verbatim: "Alpha checked"), systemImage: Self.symbol),
            .custom(id: "custom:zeta", title: Text(verbatim: "Zeta checked"), systemImage: Self.symbol)
        ])
    }

    @Test("The same marks in another order show the same kinds in the same order")
    func orderOfMarksDoesNotMatter() {
        let marks = [
            Self.mark(.photo),
            Self.mark(.custom("beta"), "Beta checked"),
            Self.mark(.email),
            Self.mark(.business, "Business details checked"),
            Self.mark(.phone)
        ]
        let shown = TrustAssessment(standing: .checked, marks: marks).verificationKinds(systemImage: Self.symbol)

        #expect(
            TrustAssessment(standing: .checked, marks: marks.reversed()).verificationKinds(systemImage: Self.symbol)
                == shown
        )
        #expect(shown.map(\.id) == ["phone", "email", "business", "photo", "custom:beta"])
    }

    @Test("A mark that had expired when the person was assessed shows no kind")
    func expiredMarkLeftOut() {
        let signals = TrustSignals(marks: [
            Self.mark(.phone, expirationDate: Self.now),
            Self.mark(.email, id: "mark-2", expirationDate: Self.now.addingTimeInterval(1))
        ])
        let assessment = TrustPolicy(operators: [Self.issuer])
            .assess(Self.person, me: PersonID.sample("person-me"), signals: signals, at: Self.now)

        #expect(assessment.verificationKinds(systemImage: Self.symbol) == [.email])
    }
}

extension RawRepresentable where RawValue == String {
    /// The value whose text is `text`, for samples whose text is known to pass the type's check.
    static func sample(_ text: String) -> Self {
        guard let value = Self(rawValue: text) else {
            preconditionFailure("\(Self.self) refuses the sample text \(text)")
        }
        return value
    }
}
