# Values

Pass the kit's views the data they show as plain values: prices, ratings, images, steps, facts, filters, products
and profiles.

## Overview

The values are the kit's smallest parts, under every view. They are plain `Sendable` structures and enumerations that
an app fills in from its own data; they hold no state, do no work and write no logs. Everything a view shows comes in
through one of them, or through the view's own parameters, and nothing else: the kit has no networking, no caching
and no pricing, ranking or matching rules of its own.

### Words

Words people read are `Text`, as the components' own further words are, so an app passes its localised wording,
formatted values (`Text(date, style: .relative)`) and its data shown as it is (`Text(verbatim: product.name)`) the
same way. A field is a `String` only where the kit works with its characters: a profile's ``ProfileSummary/name``,
which it makes initials from, a ``PostalAddress``, which a form edits, and a ``Promotion/code``, which people copy.

Values shown in lists or acted on are `Identifiable` by an identifier the app chooses, which the kit's logs write only
redacted. Words shown together in one place, such as a profile's tags or a delivery's notes, are arrays of `Text` in
the order they're shown.

### Money

A ``Price`` is a `Decimal` amount with an ISO 4217 currency code, never a `Double`, and the views format it in the
person's locale. The one thing the kit works out about money is the discount a badge shows, with
``Price/discountFraction(from:)``: rounded down to a whole percent, so a badge never promises more than the real
saving, and hidden under 1%.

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
``AuctionState`` show only the counts and dates the app passes in. A ``ProfileSummary/Photo`` the person may not see
yet is concealed by the app, which keeps the photo off the phone until it's allowed.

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
