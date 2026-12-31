import Foundation
import NamusKitListings
import NamusKitListingsUI
import NamusKitModeration
import NamusKitUI
import SwiftUI
import Testing

/// The listings kits' words: every state, owner's move, field, problem, alert frequency and price period has an
/// English default from the kit's own catalogue, and an app's words replace each group. The reasons a listing is
/// reported for are the item reasons of the kit's report catalogue, the fallback an app gives its report desk.
struct ListingWordsTests {
    /// What `resource` says in English, with numbers in the en_US style.
    static func english(_ resource: LocalizedStringResource) -> String {
        var resource = resource
        resource.locale = Locale(identifier: "en_US")
        return String(localized: resource)
    }

    // MARK: Defaults

    @Test(
        "Each state has its word, and a closed listing says whether it sold",
        arguments: [
            (Listing.State.draft, nil, "Draft"),
            (.inReview, nil, "Under review"),
            (.live, nil, "Active"),
            (.paused, nil, "Paused"),
            (.closed, Listing.Closing.Outcome.completed, "Sold"),
            (.closed, .withdrawn, "Closed"),
            (.closed, nil, "Closed"),
            (.expired, nil, "Expired"),
            (.rejected, nil, "Rejected"),
            (.removed, nil, "Removed")
        ]
    )
    func state(_ state: Listing.State, _ outcome: Listing.Closing.Outcome?, _ word: String) {
        #expect(Self.english(ListingWords.standard.state(state, outcome)) == word)
    }

    @Test("Every state has a word")
    func everyState() {
        for state in Listing.State.allCases {
            #expect(Self.english(ListingWords.standard.state(state, nil)).isEmpty == false)
        }
    }

    @Test(
        "Each of the owner's moves has its word, in title case",
        arguments: [
            (Listing.Move.submit, "Publish"),
            (.edit, "Edit"),
            (.pause, "Pause"),
            (.resume, "Resume"),
            (.close, "Mark as Sold"),
            (.renew, "Renew"),
            (.appeal, "Appeal")
        ]
    )
    func ownerMove(_ move: Listing.Move, _ word: String) throws {
        let resource = try #require(ListingWords.standard.move(move))
        #expect(Self.english(resource) == word)
    }

    @Test("Every owner's move has a word, and the moderators' and time's have none")
    func everyMove() {
        for move in Listing.Move.allCases {
            #expect((ListingWords.standard.move(move) != nil) == (move.mover == .owner), "\(move)")
        }
    }

    @Test(
        "Each field a listing always has is named",
        arguments: [
            (ListingField.category, "Category"),
            (.title, "Title"),
            (.details, "Description"),
            (.price, "Price"),
            (.photos, "Photos"),
            (.locality, "Location"),
            (.attribute(.sample("unknown")), "Details")
        ]
    )
    func fieldName(_ field: ListingField, _ word: String) {
        #expect(Self.english(ListingWords.standard.fieldName(field)) == word)
    }

    @Test(
        "Each problem says what's wrong and how to put it right, with its number",
        arguments: [
            (ListingProblem.Kind.missing, "Required"),
            (.tooShort(minimum: 5), "Use at least 5 characters"),
            (.tooLong(maximum: 60), "Use at most 60 characters"),
            (.belowMinimum(10), "Enter 10 or more"),
            (.aboveMaximum(20_000), "Enter 20,000 or less"),
            (.notOnStep(5), "Use steps of 5"),
            (.notAnOption, "Choose one of the options"),
            (.tooFewChosen(minimum: 2), "Choose at least 2"),
            (.tooManyChosen(maximum: 3), "Choose at most 3"),
            (.tooEarly, "Choose a later date"),
            (.tooLate, "Choose an earlier date"),
            (.wrongKind, "This doesn't fit here"),
            (.notApplicable, "This doesn't apply to this category"),
            (.fixed, "This can't change once the listing has been live"),
            (.rejected(code: "blocked-word", message: nil), "This wasn't accepted")
        ]
    )
    func problem(_ kind: ListingProblem.Kind, _ word: String) {
        #expect(Self.english(ListingWords.standard.problem(ListingProblem(.title, kind))) == word)
    }

    @Test(
        "Each alert frequency has its word",
        arguments: [
            (SavedSearch.Alerts.off, "Off"), (.asTheyCome, "As they come"), (.daily, "Daily"), (.weekly, "Weekly")
        ]
    )
    func alerts(_ alerts: SavedSearch.Alerts, _ word: String) {
        #expect(Self.english(ListingWords.standard.alerts(alerts)) == word)
    }

    @Test(
        "Each price period has its option",
        arguments: [
            (Listing.Pricing.Period.hour, "Per hour"), (.day, "Per day"), (.week, "Per week"), (.month, "Per month"),
            (.year, "Per year")
        ]
    )
    func period(_ period: Listing.Pricing.Period, _ word: String) {
        #expect(Self.english(ListingWords.standard.period(period)) == word)
    }

    @Test("The report catalogue lists the six reasons for items alone; something else, last, alone asks for details")
    func reportCatalogue() throws {
        let catalogue = try ListingWords.reportCatalogue(locale: Locale(identifier: "en_US")).validated()
        let reasons = catalogue.reasons

        #expect(reasons.map(\.id.rawValue) == [
            "scam", "prohibited", "offensive", "wrong-category", "unavailable", "other"
        ])
        #expect(reasons.map(\.title) == [
            "Scam or fraud", "Not allowed on the marketplace", "Offensive or inappropriate", "Wrong category",
            "No longer available", "Something else"
        ])
        #expect(reasons.map(\.requiresDetails) == [false, false, false, false, false, true])
        #expect(reasons.allSatisfy { $0.subjects == [.item] })
        #expect(catalogue.reasons(for: .item).first == reasons)
        for kind in [ReportSubject.Kind.person, .message, .media] {
            #expect(catalogue.reasons(for: kind).first.isEmpty, "\(kind)")
        }
    }

    @Test(
        "The report catalogue's titles are the kit's words in the locale it's made for",
        .enabled(if: StringCatalogTests.stringsAreCompiled, "Only builds that compile String Catalogs translate")
    )
    func reportCatalogueLocale() throws {
        let strings = try StringCatalogTests.strings()
        let english = ListingWords.reportCatalogue(locale: Locale(identifier: "en_US")).reasons.map(\.title)
        let hindi = ListingWords.reportCatalogue(locale: Locale(identifier: "hi")).reasons.map(\.title)

        let translated = try english.map { key in
            let entry = try #require(strings[key], "\(key) is one of the kit's words")
            let localization = try #require(StringCatalogTests.localizations(of: entry)["hi"], "\(key) in Hindi")
            return StringCatalogTests.forms(of: localization)[""] ?? ""
        }
        #expect(hindi == translated)
        #expect(hindi != english)
    }

    @Test(
        "A saved heart that couldn't change says which way, and when the saved listings are full",
        arguments: [
            (true, ListingsError.limitReached, "Your saved listings are full"),
            (true, .notAllowed, "Couldn't save the listing"),
            (false, .notAllowed, "Couldn't remove the listing from saved")
        ]
    )
    func savingFailed(_ isSaving: Bool, _ error: ListingsError, _ word: String) {
        #expect(Self.english(ListingWords.standard.savingFailed(isSaving, error)) == word)
    }

    // MARK: Replacing

    @Test("An app's words replace each group, and leave the others standard")
    func replacing() {
        var words = ListingWords.standard
        words.state = { state, outcome in
            state == .paused ? "Reserved" : ListingWords.standard.state(state, outcome)
        }
        words.move = { _ in "Go" }
        words.fieldName = { _ in "Field" }
        words.problem = { _ in "Wrong" }
        words.alerts = { _ in "Sometimes" }
        words.period = { _ in "Now and then" }
        words.savingFailed = { _, _ in "Not now" }

        #expect(Self.english(words.state(.paused, nil)) == "Reserved")
        #expect(Self.english(words.state(.live, nil)) == "Active")
        #expect(words.move(.appeal).map(Self.english) == "Go")
        #expect(Self.english(words.fieldName(.title)) == "Field")
        #expect(Self.english(words.problem(ListingProblem(.title, .missing))) == "Wrong")
        #expect(Self.english(words.alerts(.daily)) == "Sometimes")
        #expect(Self.english(words.period(.day)) == "Now and then")
        #expect(Self.english(words.savingFailed(true, .limitReached)) == "Not now")
    }

    @Test("Words made with only some groups take the standard ones for the rest")
    func partial() {
        let words = ListingWords(alerts: { _ in "Sometimes" })
        #expect(Self.english(words.alerts(.weekly)) == "Sometimes")
        #expect(Self.english(words.state(.expired, nil)) == "Expired")
    }
}
