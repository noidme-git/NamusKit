# ``NamusKitListingsUI``

Listings on NamusKitUI: NamusKitListings' values as the values NamusKitUI's views show, and the model behind the form
that writes a listing. The kit draws no views of its own: the app lays out its screens from NamusKitUI's parts, and
these give them everything to show.

## Overview

The mappings are extensions of NamusKitUI's values, so nothing is copied, and each rule lives in one place:

- ``NamusKitUI/FilterFacet`` from a ``NamusKitListings/ListingAttribute``, and the price's facet, with their options
  as ``NamusKitUI/FilterFacet/Option``s; what a person chooses in them, a ``NamusKitUI/FilterSelection``, goes into a
  ``NamusKitListings/ListingQuery`` with ``NamusKitListings/ListingQuery/applying(_:from:)`` and comes back from one
  with ``NamusKitUI/FilterSelection/init(_:facets:)``.
- ``NamusKitUI/NumberFormat`` from a ``NamusKitListings/ListingAttribute/Measure``: the one place a listing's numbers
  get their format, for its filters and its facts alike.
- ``NamusKitUI/ProductSummary`` from a ``NamusKitListings/Listing``, sponsored exactly when a paid placement is active
  while it's live; ``NamusKitUI/Pricing`` from its price, a range and a period included.
- ``NamusKitUI/Fact`` from an attribute's value, for a listing's page.
- ``NamusKitUI/Quota`` from an ``NamusKitListings/Allowance``, for a quota meter.
- ``NamusKitUI/RequestStatus`` and ``NamusKitUI/RequestAction`` from a ``NamusKitListings/ListingOffer``, for request
  rows and their action bar.
- ``NamusKitUI/ThreadSummary/Subject`` from a ``NamusKitListings/Listing/Reference``, for a chat row about a listing.
- NamusKitChatUI's ``NamusKitChatUI/ConversationRecord/Subject`` from a listing's identifier and back, in the app's
  ``ListingSubjectForm``, and its ``NamusKitChatUI/MessageRecord/Offer`` from an offer's step and back, in the
  listing's currency, for a conversation about a listing.
- ``NamusKitUI/ValidationMessage/Reason`` from a ``NamusKitListings/ListingProblem/Kind``, so a field marks a
  listing's problem as it marks every other.

Words the backend gives, such as an attribute's title or an option's, are shown as they are, never looked up in a
catalogue. Numbers, money, measures, lists and dates go through format styles, so they come out in the person's
digits and units. The words the backend doesn't give, such as a listing's states, the owner's moves and what each
problem says, are in one ``ListingWords``: ``ListingWords/standard`` has them in every language the kits ship, and an
app replaces any group of them, such as calling a paused listing "Reserved":

```swift
var words = ListingWords.standard
words.state = { state, outcome in
    state == .paused ? "Reserved" : ListingWords.standard.state(state, outcome)
}
```

``ListingDraftModel`` is the brains of the posting form: a draft the ``NamusKitListings/ListingCenter`` keeps, its
fields as bindings, the options each choice offers, and the problems the centre finds, shown once the person left a
field or tried to submit. ``SavedListingsModel`` binds each card's heart to the person's saved listings.
``ListingConversationActions`` puts the owner's Mark as Sold in the menu of the card pinned over a conversation, and
``ListingOfferPolicy`` takes a conversation's offer steps to the centre and offers only the answers the listing's rules
allow, as <doc:ChatsAboutListings> shows.

## Which part draws each piece

| Piece | NamusKitUI's part | From |
|---|---|---|
| A listing in results, a grid or a shelf | `ProductCard` in a `GridTemplate` or a `Shelf` | ``NamusKitUI/ProductSummary/init(_:at:subtitle:notes:highlights:)``, ``SavedListingsModel/isSaved(_:)`` |
| The owner's listings by state | `TabStrip` with counts; `ProductCard` with the state as a `Highlight` and the moves in its menu | `ownListingCounts(at:lifecycle:)`, `ownerMoves(for:)`, ``ListingWords/state``, ``ListingWords/move`` |
| A listing's page | `ProductGallery`, `PriceLabel`, `FactList`, `ExpandableText`, `LocationCard` | ``NamusKitUI/Fact`` from each attribute's value |
| Choosing a category | `CategoryBrowserTemplate`, `CategoryTile` | `CategoryTree` |
| The posting form | `StepFlowTemplate` or `FormTemplate`, with the field for each attribute's kind, `PhotoSlotGrid` and `LocationPicker` | ``ListingDraftModel`` |
| Filters and sorting | `FilterSheet`, `FilterBar`'s quick chips, `SortMenu` | ``NamusKitUI/FilterFacet``, ``NamusKitUI/FilterSelection`` |
| Saved searches | `ListRow` with a `Badge` of new listings; the alerts in a menu | `SavedSearch`, ``ListingWords/alerts`` |
| Allowances | `QuotaMeter` | ``NamusKitUI/Quota`` |
| Offers in lists | `RequestRow`, `RequestActionBar` | ``NamusKitUI/RequestStatus``, ``NamusKitUI/RequestAction`` |
| A conversation about a listing | the chat row's subject; `ProductCard` pinned over the conversation, with the owner's moves in its menu; `OfferCard` for its offers | ``NamusKitUI/ThreadSummary/Subject``, ``ListingSubjectForm``, ``ListingConversationActions``, ``ListingOfferPolicy``: <doc:ChatsAboutListings> |
| Reporting a listing | `reportSheet(item:)` from the listing's `OverflowMenu` | ``NamusKitListings/Listing/reportSubject``, NamusKitModerationUI's `ReportFiling`, ``ListingWords/reportCatalogue(locale:)`` |

## A field for each kind of attribute

A category's schema says what its listings hold, so the form asks for its attributes in one switch, from an
attribute's kind to the part that takes it. Each attribute is labelled by its title as the backend gives it:

```swift
@ViewBuilder
func field(for attribute: ListingAttribute, in model: ListingDraftModel, currencyCode: String) -> some View {
    let key = attribute.key
    let field = ListingField.attribute(key)
    let error = model.error(for: field)
    let isRequired = model.isRequired(field)
    switch attribute.kind {
    case .text(_, let isMultiline):
        FormField(attribute.title, text: model.text(field), error: error, limit: model.limit(for: field),
                  isRequired: isRequired, axis: isMultiline ? .vertical : .horizontal)
    case .number(_, _, let measure):
        FormField(attribute.title, value: model.amount(key), format: NumberFormat(measure),
                  error: error, isRequired: isRequired)
    case .money:
        FormField(attribute.title, value: model.amount(key), format: .currency(code: currencyCode),
                  error: error, isRequired: isRequired)
    case .choice(let choice) where choice.allowsMultiple:
        ChipGroup(attribute.title, options: model.options(for: key), selection: model.choices(key),
                  limit: model.limit(for: field))
    case .choice:
        FormField(Text(verbatim: attribute.title), selection: model.choice(key), options: model.options(for: key),
                  placeholder: Text("Choose"), error: error, isRequired: isRequired)
    case .flag:
        Toggle(attribute.title, isOn: model.flag(key))
    case .date:
        DateField(attribute.title, date: model.date(key), error: error)  // the app's date field
    }
}
```

A choice with many options, such as a model among hundreds, reads better as an `OptionSearchList`, searched and
indexed by the options' groups.

## The posting form in steps

Give each step its fields, and `StepFlowTemplate` its problems, so a step people can't leave says what to fix and
takes them to it:

```swift
struct PostListingFlow: View {
    @State private var model: ListingDraftModel
    @State private var step = 0
    @FocusState private var focus: ListingField?

    var body: some View {
        let fields = Self.steps[step]
        let problems = model.problems(in: fields)
        StepFlowTemplate(step: $step, count: Self.steps.count, canContinue: problems.isEmpty,
                         focus: $focus, problems: problems) {
            PostListingStep(model: model, fields: fields, focus: $focus)
        } bar: { flow in
            if flow.isLast {
                ActionBar(primary: BarAction("Publish") { flow.finish { Task { await model.submit() } } })
            } else {
                ActionBar(primary: BarAction("Continue") { flow.next() })
            }
        }
        .onDisappear { Task { await model.leave() } }
    }
}
```

The model keeps the draft a moment after each change, so the person can leave and come back. A field's error shows
once they leave it, with `fieldDidEndEditing(_:)`, or try to go on; a submit with problems sends nothing and shows
them all.

## Saved listings

A card's heart is a binding from ``SavedListingsModel``. It fills at once, and goes back by itself when the change
couldn't be made, which the model says once, for a toast:

```swift
ProductCard(ProductSummary(listing, at: now), isSaved: saved.isSaved(listing.id)) { open(listing) }
    .toast(item: $saved.failure) { failure in Toast(failure.message) }
```

A saved listing that has gone shows as unavailable while `snapshot.isAvailable(_:at:lifecycle:)` is false.

## Photos as they upload

Each photo uploads as it's added. ``ListingDraftModel/photos`` shows each upload in `PhotoSlotGrid`'s upload control,
waiting, on its way or failed, until the backend keeps it, and the grid's Try Again goes to the model:

```swift
PhotoSlotGrid(model.photos, maximum: model.limit(for: .photos) ?? .max) {
    isPickingPhoto = true
} onRetry: { id in
    model.retryUpload(of: id)
}
.toast(item: model.photoRemoval) { removal in
    Toast(Text("^[\(removal.count) photo](inflect: true) removed"), actionTitle: Text("Undo")) {
        model.undoPhotoRemoval()
    }
}
```

A photo removed leaves the form at once, as the grid removes without asking. The centre keeps it, its upload and its
bytes, while ``ListingDraftModel/photoRemoval``'s toast shows, so its Undo puts the photo back where it was; once the
toast goes, the form goes (``ListingDraftModel/leave()``), or the draft is submitted, the centre drops the photo and
deletes its uploaded copy. The toast's words are the app's.

## Saved searches' alerts

How often a saved search alerts is a choice in its menu, each in ``ListingWords/alerts``' words, in
`SavedSearch.Alerts`' order:

```swift
Picker(selection: $search.alerts) {
    ForEach(SavedSearch.Alerts.allCases, id: \.self) { alerts in
        Text(words.alerts(alerts)).tag(alerts)
    }
} label: {
    Text("Alerts")  // the app's label
}
.pickerStyle(.menu)
.onChange(of: search.alerts) { Task { try await center.saveSearch(search) } }
```

The alerts themselves come from the centre's `checkSavedSearches()`, run from the app's background refresh, as
NamusKitListings' getting-started article shows; the notification's words are the app's.

## Reporting a listing

A listing is reported from its own menu of more actions, with NamusKitUI's report sheet, never from a person's safety
menu, which is about a person. The report is NamusKitModeration's, on the listing as an item: its
``NamusKitListings/Listing/reportSubject``, `ReportSubject.item` by the listing's identifier, owned by its owner. It
goes through NamusKitModerationUI's `ReportFiling` to the app's `ReportDesk`, with the reasons the desk's catalogue
lists for items:

```swift
import NamusKitModeration
import NamusKitModerationUI

@State private var reporting: Listing?

OverflowMenu(items: [
    MenuAction(id: "report", "Report", systemImage: "flag") { reporting = listing }
])
.reportSheet(
    item: $reporting,
    title: Text("Report listing"),
    question: Text("Why are you reporting this listing?"),
    reasons: filing.reasons(catalogue, for: .item)
) { listing, reasonID, details in
    try await filing.file(listing.reportSubject, reasonID: reasonID, details: details)
}
```

`filing` is a `ReportFiling` beside the app's started desk, and `catalogue` the desk's, as NamusKitModerationUI's
landing page shows under Getting started. The reasons are the operator's, titled in the person's language. An app whose
operator publishes no catalogue of its own gives its desk ``ListingWords/reportCatalogue(locale:)`` as the fallback: its
item reasons are the kit's six reasons to report a listing, in every language the kits ship. A reason that needs the
person's words, such as "Something else", has `requiresDetails`, and the desk refuses a report for it without them. The
sheet's title and question are the app's.

The desk files the report as a ticket with its number at once and sends it through its own outbox, so the sheet says
it went as soon as it's filed, and the ticket comes back to the app to keep or show. Neither the centre nor the
listing service sends reports.

## Topics

### Filters

- ``NamusKitUI/FilterFacet``
- ``NamusKitUI/FilterSelection``
- ``NamusKitUI/NumberFormat``

### Showing listings

- ``NamusKitUI/ProductSummary``
- ``NamusKitUI/Pricing``
- ``NamusKitUI/Fact``
- ``NamusKitUI/ThreadSummary``

### Allowances and offers

- ``NamusKitUI/Quota``
- ``NamusKitUI/RequestStatus``
- ``NamusKitUI/RequestAction``

### The posting form

- ``ListingDraftModel``
- ``NamusKitUI/ValidationMessage``

### Saved listings

- ``SavedListingsModel``

### Conversations about listings

- <doc:ChatsAboutListings>
- ``ListingSubjectForm``
- ``ListingConversationActions``
- ``ListingOfferPolicy``
- ``NamusKitChatUI/ConversationRecord``
- ``NamusKitChatUI/MessageRecord``

### Words

- ``ListingWords``
