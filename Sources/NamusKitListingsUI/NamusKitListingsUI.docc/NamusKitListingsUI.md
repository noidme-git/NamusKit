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
- ``NamusKitUI/ValidationMessage/Reason`` from a ``NamusKitListings/ListingProblem/Kind``, so a field marks a
  listing's problem as it marks every other.

Words the backend gives, such as an attribute's title or an option's, are shown as they are, never looked up in a
catalogue. Numbers, money, measures, lists and dates go through format styles, so they come out in the person's
digits and units. The words the backend doesn't give come from the app, in one ``ListingWords``.

``ListingDraftModel`` is the brains of the posting form: a draft the ``NamusKitListings/ListingCenter`` keeps, its
fields as bindings, the options each choice offers, and the problems the centre finds, shown once the person left a
field or tried to submit.

## Reporting a listing

A listing is reported from its own menu of more actions, with the kit's report sheet, never from a person's safety
menu, which is about a person:

```swift
@State private var reporting: Listing?

OverflowMenu(items: [
    MenuAction(id: "report", "Report", systemImage: "flag") { reporting = listing }
])
.reportSheet(
    item: $reporting,
    title: Text("Report listing"),
    question: Text("Why are you reporting this listing?"),
    reasons: reasons
) { listing, reasonID, details in
    _ = try await center.report(ListingReport(listingID: listing.id, reasonID: reasonID, details: details))
}
```

Each ``NamusKitUI/ReportForm/Reason``'s identifier is the ``NamusKitListings/ListingReport/reasonID`` the backend
receives, and a reason that needs words, such as "Something else", has `requiresDetails`. The centre queues the report
and sends it once, so the sheet says it went as soon as it's queued.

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
- ``ListingWords``
- ``NamusKitUI/ValidationMessage``
