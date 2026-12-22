# ``NamusKitListings``

Listings for any marketplace, such as things for sale, homes to rent, jobs and services: a listing's life and its
moves, category schemas and their checks, and offers between a buyer and a seller, with no views and no words of its
own.

## Overview

The values here are a marketplace's, whatever backend holds it: a ``Listing`` with what its owner wrote, its
``ListingContent``; the ``ListingCategory`` it's in, whose ``ListingSchema`` says what its listings hold; a
``ListingOffer`` and its rounds; the ``Allowance``s and ``ListingPackage``s that meter what a person may post; and the
``SavedSearch``es a person keeps. The backend is the authority on each of them: the kit's rules let an app show what's
allowed, and what's wrong, before the person tries.

Every word a person sees comes from the backend, such as category, attribute and option titles and the moderators'
reasons, or from the app, such as field names, state names and what each problem means. So the kit ships no strings.
Identifiers are checked where they come in, people are NamusKitCore's `PersonID`s, and code that logs writes an
identifier only redacted, never a title, an amount or a place.

## Topics

### Listings

- ``Listing``
- ``ListingContent``
- ``ListingField``
- ``AttributeValue``

### A listing's life

- ``ListingLifecycle``

### Categories and schemas

- ``ListingCategory``
- ``CategoryTree``
- ``ListingSchema``
- ``ListingAttribute``
- ``ListingProblem``

### Offers

- ``ListingOffer``
- ``ListingOffer/Negotiation``

### Allowances and packages

- ``Allowance``
- ``ListingPackage``
- ``PackageOrder``

### Saved searches

- ``ListingQuery``
- ``ListingResults``
- ``SavedSearch``

### Moderation and reports

- ``ModerationDecision``
- ``ListingReport``

### Drafts and changes

- ``ListingDraft``
- ``ListingWrite``

### Errors

- ``ListingsError``
