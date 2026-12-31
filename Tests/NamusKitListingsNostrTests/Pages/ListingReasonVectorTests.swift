import Foundation
import NamusKitCore
import NamusKitListings
@testable import NamusKitListingsNostr
import NamusKitNostr
import NamusKitTesting
import Testing

/// The relay vectors' `listing-reasons` area: what each answer of the app's relay to a new listing means to the person
/// posting it, as the service composed from the generic parts makes of it, so a relay words its answers, and names the
/// rules behind them, to mean what it intends. A rule that names a field of the event (`[rule@field]`) is a problem
/// with the part of the listing that field carries: the details for `content`, the price for `price`, and so on. The
/// answers that name a rule give the words and rule names of the kit's relay's public-listings template, beside the
/// limits' `quota` rules, which the kit reads by their family.
///
/// Each case's `input` holds the relay's `message`, read with the service's default held pattern,
/// `restricted: held …`; its `expect` holds the listing's `state` once the relay has it, or the kit's `error`, with an
/// invalid listing's problems' `fields` and `codes`, and a rate limit's `retryAfter` in whole seconds.
@Suite(.timeLimit(.minutes(1)))
struct ListingReasonVectorTests {
    /// An answer of the app's relay to a listing.
    struct Sample: Sendable, CustomTestStringConvertible {
        let name: String
        let message: String

        init(_ name: String, _ message: String) {
            self.name = name
            self.message = message
        }

        var testDescription: String { name }
    }

    /// Answers that keep the listing: the relay has it, had it already, or holds it for review.
    static let kept = [
        Sample("duplicate", "duplicate: have this event"),
        Sample("held", "restricted: held for review [hold.new-key]"),
        Sample("held-naming-a-field", "restricted: held for review [hold.price@price]")
    ]

    /// Rules that name the event's field a problem is in, each the field of a listing it carries, or none.
    static let fields = [
        Sample("field-content", "invalid: contact details aren't allowed [content.contact@content]"),
        Sample("field-summary", "invalid: a tag's value is too long [size.tag-value@summary]"),
        Sample("field-title", "invalid: a tag's value is too long [size.tag-value@title]"),
        Sample(
            "field-price", "invalid: a price isn't an amount, a currency and perhaps a frequency [price.form@price]"
        ),
        Sample(
            "field-price-max",
            "invalid: a price's upper amount isn't an amount from the price up [price.range@price_max]"
        ),
        Sample("field-label", "invalid: a label the category doesn't take [catalogue.label@l]"),
        Sample("field-image", "invalid: a photo isn't on an accepted photo server [mediaurls.host@image]"),
        Sample("field-imeta", "invalid: a photo's address isn't its hash [mediaurls.hash@imeta]"),
        Sample("field-geohash", "invalid: area tags aren't one place's cells [geochain.chain@g]"),
        Sample("field-location", "invalid: a tag's value is too long [size.tag-value@location]"),
        Sample("field-topic", "invalid: not one category and its parents [catalogue.category@t]"),
        Sample("field-key", "invalid: a tag's value is malformed [tags.malformed@d]"),
        Sample("field-expiration", "invalid: expires too far ahead [expiry.ahead@expiration]"),
        Sample("field-spec", "invalid: a required attribute is missing [catalogue.required@spec]"),
        Sample("invalid-without-a-rule", "invalid: bad tag")
    ]

    /// Limits, waits and sign-ins.
    static let limits = [
        Sample("quota-active", "blocked: five active listings in a category at most [quota.active-per-category]"),
        Sample("quota-new-per-day", "rate-limited: ten new listings a day [quota.new-per-day]"),
        Sample("rate-with-a-wait", "rate-limited: too many events, try again later [rate.network retry=3]"),
        Sample("rate-without-a-wait", "rate-limited: slow down"),
        Sample("auth-required", "auth-required: sign in to post listings")
    ]

    /// Refusals for good, and answers that say only to try again later.
    static let refusals = [
        Sample("rejected-in-review", "blocked: rejected in review"),
        Sample("kind-not-accepted", "blocked: kind 30402 is not accepted by this relay"),
        Sample("restricted", "restricted: members only"),
        Sample("proof-of-work", "pow: difficulty 20 is less than 28"),
        Sample("dates-past", "invalid: dated too far in the past [dates.past]"),
        Sample("replaced", "replaced: have newer event"),
        Sample("deleted", "deleted: user requested deletion"),
        Sample("muted", "mute: not passed on"),
        Sample("relay-error", "error: the database is down"),
        Sample("no-code", "something went wrong")
    ]

    static let samples = kept + fields + limits + refusals

    /// What posting the sample bicycle comes to when the app's relay answers it with `message`.
    static func answer(to message: String) async throws -> KitAnswer {
        let clock = ManualClock(startDate: Samples.now)
        let relay = InMemoryRelay(url: Marketplace.appURL, now: { clock.date })
        await relay.setPolicy { event in event.kind == .listing ? RelayReason(message) : nil }
        let service = NostrListingService(
            relays: relay,
            signer: LocalSigner(Samples.seller),
            people: .npub,
            codec: ListingEventCodec(categories: try Samples.categories()),
            configuration: .init(relay: Marketplace.appURL, indexing: Marketplace.indexing),
            store: InMemoryFileStore(),
            photos: nil,
            moderation: nil,
            now: { clock.date },
            log: .disabled
        )
        do throws(ListingsError) {
            return KitAnswer(try await service.create(in: Samples.bicycles, Samples.content(), key: Samples.write))
        } catch {
            return KitAnswer(error)
        }
    }

    @Test func aRuleNamingAFieldOfTheEventIsAProblemWithThePartOfTheListingItCarries() async throws {
        let expected: [String: [String]] = [
            "content": ["details"], "summary": ["details"], "title": ["title"], "price": ["price"],
            "price_max": ["price"], "l": ["price"], "negotiable": ["price"], "image": ["photos"], "imeta": ["photos"],
            "g": ["locality"], "location": ["locality"], "t": ["category"], "d": [], "expiration": [], "spec": []
        ]
        for (field, fields) in expected {
            let answer = try await Self.answer(to: "invalid: not taken [rule.check@\(field)]")
            #expect(answer == KitAnswer(.invalid(fields.map { name in
                ListingProblem(Self.field(named: name), .rejected(code: "invalid", message: nil))
            })), "\(field)")
        }
    }

    @Test func aHeldListingIsInReviewAndADuplicateIsLive() async throws {
        #expect(try await Self.answer(to: "restricted: held for review [hold.new-key]").state == "inReview")
        #expect(try await Self.answer(to: "duplicate: have this event").state == "live")
    }

    @Test func aQuotaIsALimitReachedWhateverItsCode() async throws {
        #expect(try await Self.answer(to: "rate-limited: ten a day [quota.new-per-day]").error == "limitReached")
        #expect(try await Self.answer(to: "blocked: five at most [quota.active-per-category]").error == "limitReached")
    }

    // MARK: The area

    @Test func theListingReasonsAreaIsWhatTheKitMakes() async throws {
        var cases: [RelayVectors.Case] = []
        for sample in Self.samples {
            cases.append(RelayVectors.Case(
                sample.name, input: ["message": sample.message], expect: try await Self.answer(to: sample.message)
            ))
        }
        try RelayVectors.check(area: "listing-reasons", cases)
    }

    /// The listing's field the vectors name `name`.
    private static func field(named name: String) -> ListingField {
        switch name {
        case "details": .details
        case "title": .title
        case "price": .price
        case "photos": .photos
        case "locality": .locality
        default: .category
        }
    }
}
