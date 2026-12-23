# Values

Pass the kit's views the data they show as plain values: prices, ratings, images, steps, facts, filters, products,
profiles, conversations, calls, links and places.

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
a conversation's ``ThreadSummary/title`` and a call's ``CallSummary/name``, which it makes initials from, a
``PostalAddress``, which a form edits, a ``Promotion/code``, which people copy, and a reaction's emoji, which it keys
the reaction by. Someone else's words, such as a message, a link's title or a question, are passed with
`Text(verbatim:)`, so they're never looked up as a key in a string table.
An address carries its country as an ISO 3166-1 code, ``PostalAddress/countryCode``, kept in upper case as a price's
currency code is, so the views can follow that country's conventions.

Values shown in lists or acted on are `Identifiable` by an identifier the app chooses, which the kit's logs write only
redacted, so a list never keys its rows by position: a profile's ``ProfileSummary/Photo`` keeps its identifier whether
it's visible or concealed, and a ``VerificationKind`` is identified by a fixed identifier for the kit's own kinds and
by the app's for its custom ones. A ``ReactionSummary`` is the one value keyed by what it shows, its emoji or its
symbol's name, so an item's reactions each show a different one; the logs never write it.

Words shown together in one place, such as a profile's tags or a delivery's notes, are arrays of `Text` in the order
they're shown, and a short highlight on a card or after a name, a product's "Bestseller", a profile's "Liked you" or a
seller's "Top rated", is one ``Highlight`` for all of them. NamusKitSearch's `HighlightedText.highlights` share only the word: they're the parts of a text
that matched a search, as ranges, and have nothing to do with a ``Highlight``. A value for search results takes those
ranges under another name.

### Conversations and calls

A list of conversations takes one ``ThreadSummary`` for each row, and a list of calls one ``CallSummary``: plain
`Equatable` values the app makes again when anything in them changes, presence and composing included, so one
person typing redraws one row, not the list. The checks and the one status shown after the other person's name are the
summary's ``VerificationKind``s and ``Highlight``. A conversation about something, such as a listing, a booking or an
order, names it in its summary's ``ThreadSummary/Subject``: its title, photo and ``Pricing``. What a person does to a
conversation from its row comes back to the app as a ``ThreadAction``, the one that applied when they chose it. A
``Presence`` says whether someone is around in the same words on a
profile, a conversation's title and a row. A sent item's marks show its ``DeliveryStatus``; its bubble joins its
neighbours by its ``RunPosition``, which the app works out from what breaks a run. Under an item, the app passes its
tallies as ``ReactionSummary`` and ``PollOption`` values; above a reply, a ``QuoteSummary``; and a ``ContentKind``
names any item with an icon and a word. A clip's player shows its ``PlaybackState``, a recording's bar its
``RecordingPhase``, and a file on its way its ``TransferState``. Photos and videos a person looks through, in a
gallery or a review, are ``GalleryItem``s, each a photo or a video with its length, as a thumbnail in a conversation
is; full screen, each is a ``MediaViewerItem``, with who sent it, when, its caption and what a person may do with it.
The updates people post, shown full screen one item after another, are each a ``Story``, its items ``Story/Item``s,
and the item showing a ``Story/Position``.

Some of these ideas have a value in a domain kit too, under another name, so an app that imports both never meets two
types with one name; the app maps one into the other, and NamusKitUI imports neither:

| Domain kit | Its value | NamusKitUI's |
|---|---|---|
| NamusKitSync | `DeliveryState` | ``DeliveryStatus``: `queued` and `sending` are pending, `accepted` is sent |
| NamusKitMessaging | `ConversationSummary` | ``ThreadSummary`` |
| NamusKitMessaging | `Reaction`, one per person | ``ReactionSummary``, one per emoji, with a count |
| NamusKitMedia | `MediaKind` | ``ContentKind`` |
| NamusKitCalls | `Call`, once it has ended | ``CallSummary``, with the same direction and `hasVideo`; its outcome comes from the call's `connectedDate` and `CallEndReason`, as ``CallSummary`` maps them: connected is answered, and an incoming call nobody answered is missed, an outgoing one unanswered |
| NamusKitNotifications | `NotificationAuthorization` | ``PermissionStatus``: `provisional` is limited |

### Links

A link in someone else's words opens only through a ``LinkDestination``: only `http` and `https` with a host make one,
and it names the host a browser would really reach, in lower case and in its "xn--" form when it's written in another
alphabet, an IPv4 address as its dotted quad however it's written, and never a user name before an "@". Its
``LinkDestination/displayString`` is plain ASCII, so no right-to-left mark can reorder it, and its cut never splits an
escape. A ``LinkSummary`` is a link's preview as the app built it; the host it shows always comes from its
destination, never from the page.

### Money

A ``Price`` is any amount of money: a `Decimal` amount with an ISO 4217 currency code, kept in upper case, never a
`Double`, and the views format it in the person's locale. An amount that came through a `Double` anyway, such as
`Decimal(19.99)`, which is 19.98999999999999488, shows the digits it was written with, $19.99. The one thing the kit
works out about money is the discount a badge shows, with ``Price/discountFraction(from:)``: rounded down to a whole
percent, so a badge never promises more than the real saving, and hidden under 1%. A ``VariantDimension/Option``
that costs other than its product carries its own price, and its own discount works out the same way. A range facet's
numbers are `Decimal`s too, snapped onto the facet's steps, so a price filter holds exactly the amounts the person saw.
An ``InstallmentPlan`` takes its payments at any interval, monthly by default. A ``Pricing`` is how something is
priced: one price or a range, "₹500 – ₹800", paid once or per hour, day, week, month or year, "₹15,000/month"; its
range's ends are kept lowest first and in one currency, and ends shown alike are one price.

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

### Screens

A screen's ``ContentPhase`` says where its content is: loading, loaded, empty, failed, or offline with the date it
was last updated. The app's data source works it out and hands it to a template, which draws placeholders, the app's
own empty and failure content, or a bar saying it's offline over the content it last had. An ``OutcomeStatus`` says
where something people asked for stands, such as a payment: done, failed, or pending until the app's server knows.
A ``SignInStep`` says where a sign-in is, and a ``SignInRejection`` why the app refused a step. A ``CallPhase``
says where a call is, from its first ring to its end. An ``UnlockMethod`` says how people unlock an app's lock.
A ``VoiceSearchPhase`` says where a search by voice is, with the app's words for each phase, and a
``GeneratedAnswerPhase`` where an answer the app's model writes is, with its words as they come.

### Honest values

Some values carry the rules of an honest interface in their shape. ``ProductSummary`` has no default for
``ProductSummary/isSponsored``, so no paid placement goes unlabelled by accident. ``StockStatus`` and ``AuctionState``
show only the counts and dates the app passes in, such as the day a pre-order ships, and an auction the app's server
closed has ended whatever the phone's clock says. A ``Quota`` and a ``TimeSlot`` show only the allowance and the
availability the app counted, and a
``Highlight`` only what the app says is true. A ``ReviewSummary`` shows only the rating, the count and the verification
the app gives; the one thing its row adds is the person's own Helpful while it's on. A ``ProfileSummary/Photo`` or a
``Fact`` the person may not see yet is concealed by the app, and a concealed value can't hold what it hides: the photo,
or the fact's value, stays off the phone until it's allowed. A distance, on a profile or a place, is only as exact as
the app makes it. A ``FilterSelection`` keeps only choices that fit the facets the app shows, and fits them again when
they change.

## Topics

### Money and ratings

- ``Price``
- ``Pricing``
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

### Filters and numbers

- ``FilterFacet``
- ``FilterSelection``
- ``NumberFormat``

### Products

- ``ProductSummary``
- ``CartLine``
- ``CartLine/AddOn``
- ``OrderSummary``
- ``OrderSummary/Line``
- ``ReviewSummary``
- ``VariantDimension``
- ``VariantDimension/Option``
- ``Highlight``
- ``StockStatus``
- ``DeliveryEstimate``
- ``PostalAddress``
- ``MenuAction``
- ``AuctionState``
- ``QuestionSummary``
- ``TimeSlot``

### Profiles

- ``ProfileSummary``
- ``VerificationKind``
- ``Presence``
- ``Quota``
- ``RequestStatus``
- ``RequestAction``

### Conversations

- ``ThreadSummary``
- ``ThreadSummary/Subject``
- ``ThreadAction``
- ``DeliveryStatus``
- ``RunPosition``
- ``QuoteSummary``
- ``ReactionSummary``
- ``PollOption``
- ``OfferSummary``
- ``ContentKind``

### Calls and media

- ``CallSummary``
- ``PlaybackState``
- ``TransferState``
- ``RecordingPhase``
- ``FlashMode``
- ``CaptureMode``
- ``GalleryItem``
- ``MediaViewerItem``
- ``Story``
- ``Story/Item``
- ``Story/Position``

### Links and places

- ``LinkDestination``
- ``LinkSummary``
- ``PlaceSummary``
- ``PermissionStatus``

### Forms and held-back content

- ``CallingCode``
- ``ValidationMessage``
- ``GateState``
- ``GateReason``

### Screens

- ``ContentPhase``
- ``OutcomeStatus``
- ``SignInStep``
- ``SignInRejection``
- ``CallPhase``
- ``UnlockMethod``
- ``VoiceSearchPhase``
- ``GeneratedAnswerPhase``
