import Foundation
import NamusKitCore
import NamusKitCoreTesting
import NamusKitListings
import NamusKitListingsUI
import NamusKitUI
import SwiftUI

/// A started listing centre over an in-memory service holding the sample bicycles' category, with its catalogue
/// read, and a draft model of a new bicycle's draft on a clock of its own.
@MainActor
struct DraftFixture {
    /// The models' options a bicycle's model offers: a racer for a road bicycle, a climber for a mountain one.
    static let models = [
        ListingAttribute.Option(id: "racer", title: "Racer", condition: .chosen(Samples.kind, anyOf: ["road"])),
        ListingAttribute.Option(id: "climber", title: "Climber", condition: .chosen(Samples.kind, anyOf: ["mountain"]))
    ]

    /// The words the tests give: each field called by its case, and each problem saying its kind.
    static let words = ListingWords(
        fieldName: { field in Text(verbatim: "\(field)") },
        problem: { problem in
            ValidationMessage(Text(verbatim: "\(problem.kind)"), reason: ValidationMessage.Reason(problem.kind))
        }
    )

    let service: InMemoryListingService
    let center: ListingCenter
    /// The clock the model's autosave waits on.
    let clock: ManualClock
    let model: ListingDraftModel

    /// A fixture whose centre and model write to `log`, with a draft in the bicycles' category.
    static func make(log: Log = .disabled) async throws -> DraftFixture {
        let centerClock = ManualClock(startDate: Samples.now)
        let service = InMemoryListingService(
            account: Samples.seller,
            categories: [Samples.category],
            loadedOptions: [Samples.model: models],
            now: { centerClock.date }
        )
        let center = ListingCenter(
            service: service,
            account: Samples.seller,
            store: InMemoryFileStore(),
            locale: Locale(identifier: "en_US_POSIX"),
            timeZone: .gmt,
            clock: centerClock,
            now: { centerClock.date },
            log: log
        )
        try await center.start()
        await center.refresh([.categories])
        let categories = try requireCategories(await center.snapshot.categories)
        let draft = await center.makeDraft(in: Samples.bicycles)
        let clock = ManualClock(startDate: Samples.now)
        let model = ListingDraftModel(
            center: center,
            draft: draft,
            categories: categories,
            currencyCode: "EUR",
            words: words,
            timeZone: .gmt,
            clock: clock,
            log: log
        )
        return DraftFixture(service: service, center: center, clock: clock, model: model)
    }

    /// The draft as the centre keeps it.
    var kept: ListingDraft? {
        get async {
            await center.snapshot.drafts.first { $0.id == model.draft.id }
        }
    }

    /// How many times the service was asked for an attribute's options.
    var optionRequests: Int {
        get async {
            await service.requests.count { $0.kind == .options }
        }
    }

    /// Fills in the draft so it has no problems: a road bicycle in Riverside for 450 euros, with one photo.
    func fillIn() async throws {
        model.text(.title).wrappedValue = "Road bicycle, 56 cm frame"
        model.choice(Samples.kind).wrappedValue = "road"
        model.amount(Samples.frameSize).wrappedValue = 56
        model.price.wrappedValue = 450
        model.locality.wrappedValue = Listing.Locality(name: "Riverside")
        try await model.addPhoto(Data([1, 2, 3]), contentType: "image/jpeg")
    }
}

/// The catalogue the centre read, or a thrown error where it read none.
private func requireCategories(_ categories: CategoryTree?) throws -> CategoryTree {
    guard let categories else { throw DraftFixtureError.noCatalogue }
    return categories
}

/// Why a draft fixture couldn't be made.
private enum DraftFixtureError: Error {
    /// The centre read no catalogue.
    case noCatalogue
}
