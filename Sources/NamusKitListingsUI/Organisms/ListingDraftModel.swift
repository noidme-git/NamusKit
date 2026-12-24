import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitUI
import Observation
import SwiftUI

/// The model behind a form that writes a listing: one draft of the person's, kept by NamusKitListings'
/// ``NamusKitListings/ListingCenter``, its fields as bindings for NamusKitUI's fields, the options each choice offers,
/// and the problems the centre finds, shown when the person is ready to hear them.
///
/// - **Writing.** Each field is a binding: ``text(_:)``, ``price``, ``amount(_:)``, ``choice(_:)`` and the others.
///   Every change goes into ``draft`` at once and is kept by the centre a moment after the person stops, after the
///   model's `autosaveDelay` on its clock; ``flush()`` keeps it at once, as between a flow's steps, and ``leave()`` as
///   the form goes. The centre stays the one owner of the draft, its checks and its photos.
/// - **What's asked.** ``attributes`` are the category's attributes asked in a form that apply to the values given so
///   far, in the schema's order. ``options(for:)`` gives a choice's options: the listed ones whose condition holds, or
///   those the backend loads for the values they depend on, asked again as those values change. ``isRequired(_:)`` and
///   ``limit(for:)`` say what a field needs.
/// - **Problems.** ``problems`` are the centre's for the draft, in its order, each named as its field is labelled,
///   for a `FormTemplate`'s or a `StepFlowTemplate`'s summary; ``firstProblemField`` is where it takes people first.
///   A field's ``error(for:)`` shows once the person left it (``fieldDidEndEditing(_:)``) or tried to submit.
/// - **Submitting.** ``submit()`` keeps the draft, then hands it to the centre, which fits its values to the schema,
///   waits for its photos and sends it once. With problems it sends nothing: every problem then shows.
/// - **Photos.** ``addPhoto(_:contentType:caption:)`` adds one after the others, through the centre, which starts its
///   upload at once; the draft takes the photo from the centre's copy, and a change kept meanwhile waits for it.
///   ``photos`` gives them to a `PhotoSlotGrid`, whose reordering and removing write through: the first is the cover.
///   Each shows its upload as the centre reports it, waiting, on its way or failed, until the backend keeps it; the
///   grid's Try Again calls ``retryUpload(of:)``. A photo removed goes from the form at once; the centre keeps it, its
///   upload and its bytes until the removal's Undo has gone: ``photoRemoval`` is the toast's item, whose Undo calls
///   ``undoPhotoRemoval()``, and whose going lets the photo go in its turn among the model's writes, so the Undo that
///   runs just after still puts it back. Leaving the form, ``leave()``, and submitting let it go too.
///
/// ```swift
/// PhotoSlotGrid(model.photos, maximum: model.limit(for: .photos) ?? .max) {
///     isPickingPhoto = true
/// } onRetry: { id in
///     model.retryUpload(of: id)
/// }
/// ```
///
/// ```swift
/// struct PostListingScreen: View {
///     @State private var model: ListingDraftModel
///     @FocusState private var focus: ListingField?
///
///     var body: some View {
///         FormTemplate(focus: $focus, problems: model.problems, onSave: { Task { await model.submit() } }) {
///             FormField("Title", text: model.text(.title))
///                 .formField(ListingField.title, focus: $focus)
///                 .onSubmit { model.fieldDidEndEditing(.title) }
///         }
///         .onDisappear { Task { await model.leave() } }
///     }
/// }
/// ```
///
/// It logs under "listings-ui.draft": at info a photo added, a photo's upload tried again, photos removed, put back or
/// let go, and a submit sent; at debug
/// the draft kept and the options loaded; at warning a submit refused for problems, with how many, options that
/// couldn't load and an upload that couldn't be tried again; at error a draft that couldn't be kept and a submit that
/// failed, by the error's kind. Identifiers are redacted; never a value the person gave.
@MainActor
@Observable
public final class ListingDraftModel {
    // MARK: What the form shows

    /// The draft as the person has written it so far.
    public internal(set) var draft: ListingDraft

    /// Why the last submit failed for something other than the draft's problems, such as a draft already being sent;
    /// nil once a submit goes, and while none failed.
    public private(set) var submitError: ListingsError?

    /// The problems the centre found in the draft, as last checked.
    private var checked: [ListingProblem] = []

    /// The fields the person has left, whose errors show.
    private var leftFields: Set<ListingField> = []

    /// Whether the person tried to submit, after which every error shows.
    private var hasTriedSubmitting = false

    /// The options loaded for each choice whose options load, for the values last asked.
    private var loadedOptions: [ListingAttribute.Key: [ListingAttribute.Option]] = [:]

    /// How far the upload of each photo with no address has got, as the centre last reported it; a photo it reports
    /// nothing for is waiting.
    var uploads: [Listing.Photo.ID: TransferState] = [:]

    /// The photos whose upload the person asked to try again, shown as waiting until the centre has it.
    var retrying: Set<Listing.Photo.ID> = []

    /// The photos the person removed, each with where it was, in the order they went, until their removal is let go
    /// and its turn among the model's writes comes: the centre keeps them, as they were, until then.
    var removedPhotos: [RemovedPhoto] = []

    /// How many removals the person made, which tells each from the one before it.
    var removalCount = 0

    // MARK: What it works with

    @ObservationIgnored let center: ListingCenter
    @ObservationIgnored private let categories: CategoryTree
    @ObservationIgnored let currencyCode: String
    @ObservationIgnored private let words: ListingWords
    @ObservationIgnored private let autosaveDelay: Duration
    @ObservationIgnored let timeZone: TimeZone
    @ObservationIgnored private let stopwatch: Stopwatch
    @ObservationIgnored let log: Log
    @ObservationIgnored let tasks = OwnedTasks<TaskKey>()
    /// Whether the draft has changes the centre hasn't kept.
    @ObservationIgnored var hasUnsavedChanges = false
    /// What each choice whose options load was last asked for, loaded or on its way.
    @ObservationIgnored private var askedOptions: [ListingAttribute.Key: OptionsQuestion] = [:]
    /// Waits for the model's last write to the centre to be over; nil before the first.
    @ObservationIgnored var lastWrite: (@Sendable () async -> Void)?

    /// Creates the model of a form for `draft`, which the centre holds, as from its `makeDraft`.
    ///
    /// - Parameters:
    ///   - center: The centre that keeps the draft, checks it and sends it.
    ///   - draft: The draft, as the centre made it or holds it.
    ///   - categories: The marketplace's categories, as the centre's snapshot holds them, whose schemas say what's
    ///     asked.
    ///   - currencyCode: The currency prices and amounts are written in, an ISO 4217 code, such as
    ///     `Listing.Pricing.defaultCurrencyCode(for:)` gives.
    ///   - words: What the fields are called and what each problem says; the kit's own by default.
    ///   - autosaveDelay: How long after the person's last change the draft is kept; a second by default.
    ///   - timeZone: The person's time zone, which decides the day a date field's date is; the device's by default.
    ///   - clock: The clock the autosave waits on.
    ///   - log: Where to write what happens, under "listings-ui.draft".
    public init(
        center: ListingCenter,
        draft: ListingDraft,
        categories: CategoryTree,
        currencyCode: String,
        words: ListingWords = .standard,
        autosaveDelay: Duration = .seconds(1),
        timeZone: TimeZone = .current,
        clock: some Clock<Duration> = ContinuousClock(),
        log: Log = .disabled
    ) {
        var log = log
        log.category = "listings-ui.draft"
        self.center = center
        self.draft = draft
        self.categories = categories
        self.currencyCode = currencyCode
        self.words = words
        self.autosaveDelay = autosaveDelay
        self.timeZone = timeZone
        stopwatch = Stopwatch(clock)
        self.log = log
        checkProblems()
        loadOptions()
        tasks.follow(.uploads, center.snapshots(), log: log) { [weak self] snapshot in
            self?.showUploads(in: snapshot)
        }
    }

    // MARK: What's asked

    /// The schema of the draft's category; nil while it has none, or one the catalogue doesn't hold.
    public var schema: ListingSchema? {
        draft.categoryID.flatMap { categories[$0]?.schema }
    }

    /// The attributes the form asks for now: those of the schema asked in a form that apply to the values given so
    /// far, in the schema's order.
    public var attributes: [ListingAttribute] {
        schema?.applicableAttributes(for: draft.content).filter { $0.uses.contains(.entry) } ?? []
    }

    /// The options a choice offers now, as NamusKitUI's fields and lists take them: its listed options whose condition
    /// holds for the values given, or the options the backend loaded for the values they depend on, none until they
    /// come.
    public func options(for key: ListingAttribute.Key) -> [FilterFacet.Option] {
        guard let attribute = attribute(key), case .choice(let choice) = attribute.kind else { return [] }
        let offered = switch choice.options {
        case .listed: attribute.offeredOptions(given: draft.content.attributes)
        case .loaded: loadedOptions[key] ?? []
        }
        return offered.map { FilterFacet.Option($0) }
    }

    /// Whether `field` must have a value: the category always does, and the rest as the schema says.
    public func isRequired(_ field: ListingField) -> Bool {
        guard let schema else { return field == .category }
        return switch field {
        case .category: true
        case .title: schema.title.length.lowerBound > 0
        case .details: schema.details.length.lowerBound > 0
        case .price: schema.price?.isRequired ?? false
        case .photos: schema.photos.lowerBound > 0
        case .locality: schema.requiresLocality
        case .attribute(let key): attribute(key)?.isRequired ?? false
        }
    }

    /// The most `field` takes: characters for text, photos for the photos, options for a choice of several; nil for
    /// no limit.
    public func limit(for field: ListingField) -> Int? {
        guard let schema else { return nil }
        switch field {
        case .title:
            return schema.title.length.upperBound
        case .details:
            return schema.details.length.upperBound
        case .photos:
            return schema.photos.upperBound
        case .attribute(let key):
            switch attribute(key)?.kind {
            case .text(let length, _)?: return length.upperBound
            case .choice(let choice)? where choice.allowsMultiple: return choice.chosenCount?.upperBound
            default: return nil
            }
        case .category, .price, .locality:
            return nil
        }
    }

    // MARK: Problems

    /// What's wrong with `field`, once the person left it or tried to submit; nil while it's fine, or before then.
    public func error(for field: ListingField) -> ValidationMessage? {
        guard hasTriedSubmitting || leftFields.contains(field),
              let problem = checked.first(where: { $0.field == field }) else { return nil }
        return ValidationMessage(problem, words: words)
    }

    /// Every problem the centre found in the draft, in its order, each named as its field is labelled: an attribute by
    /// its title, the rest by the model's words.
    public var problems: [FormProblem<ListingField>] {
        checked.map { FormProblem($0.field, name: name(of: $0.field), ValidationMessage($0, words: words)) }
    }

    /// The problems in `fields` only, such as one step's of a `StepFlowTemplate`, in the centre's order.
    public func problems(in fields: Set<ListingField>) -> [FormProblem<ListingField>] {
        problems.filter { fields.contains($0.field) }
    }

    /// The field with the first problem, which a form's summary takes people to first; nil with none.
    public var firstProblemField: ListingField? {
        checked.first?.field
    }

    /// Notes that the person left `field`, so its error shows from now on.
    public func fieldDidEndEditing(_ field: ListingField) {
        leftFields.insert(field)
    }

    // MARK: Keeping and sending

    /// Keeps the draft at once, and checks it, rather than after the autosave's delay: between steps, or before a step
    /// reads its problems, the photos removed kept for their Undo; as the form goes, ``leave()`` lets them go.
    public func flush() async {
        tasks.cancel(.autosave)
        await save()
        await check()
    }

    /// Keeps the draft, then submits it through the centre, which fits its values to the schema and sends it once. The
    /// photos removed go with it for good, their Undo gone.
    ///
    /// - Returns: The change's key, to follow with the centre's `outcome(of:)`; nil while the draft has problems, which
    ///   then all show, or when the centre can't take it, as ``submitError`` says.
    public func submit() async -> ListingWrite.ID? {
        letPhotoRemovalGo()
        await flush()
        do throws(ListingsError) {
            let write = try await center.submit(draft.id)
            submitError = nil
            log.info("Submitted the draft \(redacted: draft.id)")
            return write
        } catch .invalid(let problems) {
            hasTriedSubmitting = true
            checked = problems
            submitError = nil
            log.warning("The draft \(redacted: draft.id) wasn't submitted: it has \(problems.count) problems")
            return nil
        } catch {
            submitError = error
            log.error("Couldn't submit the draft \(redacted: draft.id): \(error)")
            return nil
        }
    }

    // MARK: Changes

    /// Makes `change` to the draft: kept after the autosave's delay, checked, and the options that depend on it loaded
    /// again. A change that changes nothing does nothing.
    func edit(_ change: (inout ListingDraft) -> Void) {
        var changed = draft
        change(&changed)
        guard changed != draft else { return }
        changed.refusal = nil
        draft = changed
        hasUnsavedChanges = true
        tasks.run(.autosave, Task { [weak self, stopwatch, autosaveDelay] in
            do {
                try await stopwatch.sleep(for: autosaveDelay)
            } catch {
                return
            }
            await self?.save()
        })
        checkProblems()
        loadOptions()
    }

    /// The attribute `key` of the draft's schema; nil for one it doesn't have.
    func attribute(_ key: ListingAttribute.Key) -> ListingAttribute? {
        schema?.attributes.first { $0.key == key }
    }

    /// Checks the draft again, on its own task, so the newest change's check is the one that lands.
    func checkProblems() {
        tasks.run(.check, Task { [weak self] in
            await self?.check()
        })
    }

    /// Asks the centre for the draft's problems, and keeps them unless a newer check replaced this one.
    private func check() async {
        let checking = draft
        let problems = await center.problems(in: checking)
        guard !Task.isCancelled, draft == checking else { return }
        checked = problems
    }

    /// Loads again the options of each choice asked now whose options load and whose values they depend on changed.
    private func loadOptions() {
        guard let category = draft.categoryID else { return }
        for attribute in attributes {
            guard case .choice(let choice) = attribute.kind, case .loaded(let keys) = choice.options else { continue }
            let values = draft.content.attributes.filter { keys.contains($0.key) }
            let asked = OptionsQuestion(category: category, values: values)
            guard askedOptions[attribute.key] != asked else { continue }
            let key = attribute.key
            let given = draft.content.attributes
            askedOptions[key] = asked
            tasks.run(.options(key), Task { [weak self, center] in
                do throws(ListingsError) {
                    let options = try await center.options(for: key, in: category, given: given)
                    guard !Task.isCancelled else { return }
                    self?.loaded(options, for: key, asked: asked)
                } catch {
                    guard !Task.isCancelled else { return }
                    self?.failedLoading(key, asked: asked, error)
                }
            })
        }
    }

    /// Keeps the options loaded for `key`, unless a newer question replaced this one.
    private func loaded(_ options: [ListingAttribute.Option], for key: ListingAttribute.Key, asked: OptionsQuestion) {
        guard askedOptions[key] == asked else { return }
        loadedOptions[key] = options
        log.debug("Loaded \(options.count) options of an attribute")
    }

    /// Forgets that `key`'s options were asked for, so the next change asks again, and keeps those loaded before.
    private func failedLoading(_ key: ListingAttribute.Key, asked: OptionsQuestion, _ error: ListingsError) {
        if askedOptions[key] == asked {
            askedOptions[key] = nil
        }
        log.warning("Couldn't load an attribute's options: \(error)")
    }

    /// What `field` is called: an attribute by its title, the rest by the model's words.
    private func name(of field: ListingField) -> Text {
        if case .attribute(let key) = field, let attribute = attribute(key) {
            return Text(verbatim: attribute.title)
        }
        return Text(words.fieldName(field))
    }
}

extension ListingDraftModel {
    /// The model's tasks, each replaced by the next of its kind.
    enum TaskKey: Hashable, Sendable {
        /// Keeping the draft after the autosave's delay.
        case autosave
        /// Checking the draft's problems.
        case check
        /// Loading the options of a choice.
        case options(ListingAttribute.Key)
        /// Following the centre's snapshots for the photos' uploads.
        case uploads
        /// Trying a photo's upload again.
        case retry(Listing.Photo.ID)
    }

    /// What a choice's options were asked for: the category and the values they depend on.
    private struct OptionsQuestion: Equatable, Sendable {
        var category: ListingCategory.ID
        var values: [ListingAttribute.Key: AttributeValue]
    }
}
