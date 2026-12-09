# Values

Pass the kit's views the data they show as plain values: prices, ratings, images, steps, facts, filters, products
and profiles.

## Overview

The values are the kit's smallest parts, under every view. They are plain `Sendable` structures and enumerations that
an app fills in from its own data: they do no I/O, keep no references and write no logs, and the few rules they hold,
such as the discount a badge shows or fitting a filter choice to its facet, are pure. Everything a view shows comes in
through one of them, or through the view's own parameters, and nothing else: the kit has no networking, no caching
and no pricing, ranking or matching rules of its own.

### Words

Words people read are `Text`, as the components' own further words are, so an app passes its localised wording,
formatted values (`Text(date, style: .relative)`) and its data shown as it is (`Text(verbatim: product.name)`) the
same way. A field is a `String` only where the kit works with its characters: a profile's ``ProfileSummary/name``,
which it makes initials from, a ``PostalAddress``, which a form edits, and a ``Promotion/code``, which people copy.
An address carries its country as an ISO 3166-1 code, ``PostalAddress/countryCode``, kept in upper case as a price's
currency code is, so the views can follow that country's conventions.

Values shown in lists or acted on are `Identifiable` by an identifier the app chooses, which the kit's logs write only
redacted, so a list never keys its rows by position: a profile's ``ProfileSummary/Photo`` keeps its identifier whether
it's visible or concealed, and a ``VerificationKind`` is identified by a fixed identifier for the kit's own kinds and
by the app's for its custom ones. Words shown together in one place, such as a profile's tags or a delivery's notes,
are arrays of `Text` in the order they're shown.

### Money

A ``Price`` is any amount of money: a `Decimal` amount with an ISO 4217 currency code, kept in upper case, never a
`Double`, and the views format it in the person's locale. An amount that came through a `Double` anyway, such as
`Decimal(19.99)`, which is 19.98999999999999488, shows the digits it was written with, $19.99. The one thing the kit
works out about money is the discount a badge shows, with ``Price/discountFraction(from:)``: rounded down to a whole
percent, so a badge never promises more than the real saving, and hidden under 1%. A range facet's numbers are
`Decimal`s too, snapped onto the facet's steps, so a price filter holds exactly the amounts the person saw. An
``InstallmentPlan`` takes its payments at any interval, monthly by default.

### Images

The kit never loads an image itself. An app implements an ``ImageLoader`` over wherever it keeps images, and hands it
down once with `imageLoader(_:)`; the views pass it an ``ImageReference`` and the size they draw at, and show a
placeholder until the image arrives or when there's no loader.

```swift
WindowGroup {
    ContentView()
        .theme(theme)
        .imageLoader(loader)
}
```

### Honest values

Some values carry the rules of an honest interface in their shape. ``ProductSummary`` has no default for
``ProductSummary/isSponsored``, so no paid placement goes unlabelled by accident. ``StockStatus`` and
``AuctionState`` show only the counts and dates the app passes in, and an auction the app's server closed has ended
whatever the phone's clock says. A ``ProfileSummary/Photo`` or a ``Fact`` the person may not see yet is concealed by
the app, and a concealed value can't hold what it hides: the photo, or the fact's value, stays off the phone until
it's allowed. A ``FilterSelection`` keeps only choices that fit the facets the app shows, and fits them again when
they change.

## Topics

### Money and ratings

- ``Price``
- ``RatingSummary``
- ``InstallmentPlan``
- ``Promotion``

### Images

- ``ImageReference``
- ``ImageLoader``
- ``SwatchFill``

### Steps and facts

- ``ProgressStep``
- ``ShipmentStage``
- ``Fact``

### Filters

- ``FilterFacet``
- ``FilterSelection``

### Products

- ``ProductSummary``
- ``StockStatus``
- ``DeliveryEstimate``
- ``PostalAddress``
- ``AuctionState``

### Profiles

- ``ProfileSummary``
- ``VerificationKind``
