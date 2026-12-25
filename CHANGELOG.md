# Changelog

Notable changes to NamusKit are written here, in the format of [Keep a Changelog](https://keepachangelog.com/en/1.1.0/).
Versions follow [Semantic Versioning](https://semver.org/spec/v2.0.0.html), with the rule for 0.x versions in
[CONTRIBUTING.md](CONTRIBUTING.md#public-api-and-versions).

## [Unreleased]

The kits had no versions before 0.1.0 and were used from `main`. This section lists what changed on `main` after commit
53b649c84 (23 December 2026) that code built on an earlier `main` notices.

### Added

- **NamusKitCore:** `PersonID`, one way for every kit to name a person, by the app's own text for them. It's never
  empty, compared and handed back but never shown, `Codable` as that text, and written to a log only with `redacted:`
  (32e81f801).
- **NamusKitNostr:** `EventAddress` and the `a`, `d` and `k` tags; a builder for NIP-09 deletion requests; the
  `EventSigner` seam, which signs, seals and opens; `ListEvent`, for NIP-51 lists with private items sealed to the
  owner's own key; and `BlossomClient`, which uploads a blob after a preflight, fetches one checked against its hash,
  deletes one, gives a blob's `canonicalURL(of:)` and signs a kind-24242 authorization for each attempt (75dc75781,
  716258286).
- **NamusKitNostr:** `UnsignedEvent.deletionTargets`, what a deletion request takes, read before it's signed, as
  `Event.deletionTargets` reads it after (e007072e7).
- **NamusKitMessaging:** a conversation about a subject. With `ConversationFiling.perSubject`, an app keeps a separate
  conversation with a person for each thing they talk about, such as an item, an order or a booking, under
  `Conversation.ID.about(_:with:)`. By default every message from a person still goes into their one conversation.
  Accepting a request accepts that person in all their conversations, and a person once accepted stays accepted when
  they write about something new (b1f302ca7, 376c6edfa).
- **NamusKitMessaging:** a message can carry one part the app defines, such as an offer or a shared item. Its text is
  the fallback an app that can't show the part shows; an edit can replace the part, and deleting the message clears it
  (37037cadf).
- **NamusKitMessaging:** `Message.Offer`, one step of an offer in a conversation (make, counter, accept, decline or
  withdraw) with its amount, currency, the subject it's about and when it lapses; every step of one offer carries the
  offer's ID. It travels as the kit's own kind of part (`Message.Offer.part(kind:)`, `Message.Offer(_:kind:)`), which
  other apps built on the kits read, and an app that can't shows the message's text. Neither side can edit an offer step
  once it's sent: it's answered or withdrawn instead (3abf0b498, f5d08c8de, 50a69306b).
- **NamusKitNotifications:** mute a conversation for 8 hours, 1 week or always, or mute a person, which covers every
  conversation with them (`MuteList`, `MuteLength`; 717879fdf).
- **NamusKitPlaces:** `Geohash.cells(containing:lengths:)` and `Geohash.cells(covering:length:limit:)` (030a65065).
- **NamusKitListings,** a new kit for any marketplace's listings, such as things for sale, homes to rent, jobs and
  services, with no interface, no words and no backend of its own:
  - values for listings, prices, photos, localities, placements (a paid one always marks the listing as an ad),
    moderators' decisions, allowances, packages, saved listings, saved searches, drafts and pending changes, with
    identifiers checked where they come in and Core's `PersonID` for people;
  - a listing's life under a lifecycle the app can change, with expiry applied as time passes, the owner's moves at any
    moment, and an appeal only while one is open;
  - category trees checked whole before use, and schemas that check a listing's attributes, giving each problem typed
    and in a fixed order;
  - offers under the marketplace's rules (an answer window, the most rounds, open offers per buyer, negotiable prices
    only), applied the same way wherever a step comes from, with a tolerance for phones' clocks, 5 minutes by default,
    that both sides apply;
  - `AllowanceLedger`, which says which allowance a listing or a placement would use; `ListingQuery`'s normalising and
    equivalence; and `Listing.Reference`, a listing a message carries as a typed part;
  - `ListingService`, a seam neutral of any backend, with `InMemoryListingService` for tests and previews;
  - `ListingCenter`, which keeps the catalogue and the person's listings, drafts, offers, saved listings, saved searches
    and allowances on the device across launches. It sends each change once through an outbox, in order and retried
    until it's done, and shows one the backend can't take yet as waiting; uploads each photo as it's added, so posting
    waits only for photos still uploading, and deletes the upload of a photo removed or a draft discarded; works out
    offers from the steps a conversation carries; ends offers, listings and sponsored placements on time; reads the
    allowances again after a listing is posted or renewed; keeps saved listings and saved searches on the phone when the
    marketplace keeps none, showing a saved listing that has gone as unavailable until it's unsaved; tells the app about
    new matches for saved searches with alerts when it refreshes in the background, as they come (with a 15-minute quiet
    period), daily or weekly, and never twice for one listing; and removes every draft, photo, cached list and change
    waiting to be sent when the app's data is erased, keeping nothing from before the wipe that arrives afterwards;
  - a Getting Started article on the protected store, refreshing, photos, packages bought in the app, saved-search
    alerts and an HTTP adapter with its error table.
- **NamusKitListingsNostr,** a new kit: the Listings kit's service over Nostr relays, with photos on Blossom hosts. A
  listing is a NIP-99 addressable event, checked before it's signed and copied to the public relays the app names, and
  the relays' answers map onto `ListingsError`: `duplicate:` is done, `rate-limited:` a retry, `restricted:` held or
  refused. A listing removed or sold gets a NIP-09 deletion on every relay it reached, those the app has since dropped
  included, and a relay that refuses it for good is left out; a sold listing first goes everywhere as sold, with a short
  expiry, for relays that ignore deletions. Once the app's relay has taken a deletion, the listing's photos leave the
  photo host, unless another of the person's listings shows them; a sold listing keeps them while its sold copy shows.
  Searches by area ask for the geohash cells that cover it, moderators' NIP-32 labels become decisions, and saved
  listings sync between the person's devices as a private NIP-51 list only their key can read.
- **NamusKitUI:** `NumberFormat`, one format for every number the kit writes or reads out: plain numbers, years, money,
  percentages, lengths, areas, and the app's own unit after the number (48 MP). Years are whole and never grouped (2015,
  not 2,015); a range of years with no step moves a year at a time with VoiceOver and the arrow keys. Its writer,
  `NumberFormat.Style`, is public, and its spoken form reads units in full, such as 1,200 square feet (1b441ae5b).
- **NamusKitUI:** `Pricing`, one price or a range from a lowest to a highest, once or per hour, day, week, month or
  year. `PriceText(_:emphasis:)` draws it in the person's locale and digits, such as "₹500 – ₹800" or "₹15,000/month",
  and VoiceOver reads it in words (f92c4b004, cbc236a26).
- **NamusKitUI:** `FormFieldTokens.affixTextRole`, the text role of a symbol, unit or code beside a field's typed digits
  (e74b6e986).
- **NamusKitUI:** `FormField(_:value:format:)`, for a number, an amount of money or a measure: it uses the number pad,
  groups digits the locale's way, shows the currency symbol or unit beside the digits, clears text that holds no number
  when the person leaves it, and VoiceOver reads the unit's name after the label (39915b4be, bcd43b81a).
- **NamusKitUI:** `LabelledInput`, the frame that lays out an input that isn't typed, such as chips, a choice list, a
  slider, a date or a rating, as a `FormField` is: label, required mark, error or help, and what VoiceOver reads.
  `ChipGroup`, `ChoiceGroup` and `RangeSlider` draw no title under `labelsHidden()` (a3a222f64).
- **NamusKitUI:** address forms name each standard part themselves: Full name, Phone number, Address line 1 and 2,
  Locality, Landmark, City, Region, Postal code and Delivery instructions. An app's own words still replace any of them
  (41dc0f135).
- **NamusKitUI:** `FilterBar` takes quick filter chips (`quickFacets`, `onShowFacet`): each shows its facet, or the
  choice made in it, and opens that one facet. A chosen price range or rating shows its value on its token, such as
  500 – 2,000 or 4 and up, in place of the facet's name, and a rating's chip and token show a star before it (dedf9e092,
  55f1ece5f).
- **NamusKitUI:** `PhoneField` can show a fixed calling code that isn't a button, for an app in one country;
  `onChooseCode` is optional (5dba5efdb).
- **NamusKitUI:** `SearchField`'s button form can rotate its prompts, with the same cross-fade as the field (db322dfca).
- **NamusKitUI:** in an allowance's last week, the line under `QuotaMeter` counts the days, "Renews in 5 days", between
  the date it shows before that and the clock on the last day (356509878).
- **NamusKitUI:** the slot that adds photos shows how many more fit, such as "12 left", and VoiceOver reads it
  (efb17e767).
- **NamusKitUI:** a progress ring for screens in a tone's colour, `.ring(onFill:)`: its arc and labels take the colour
  that reads on that fill, over a faint track (7d69060d6).
- **NamusKitUI:** conversation rows can name what a conversation is about, with a title, a photo and a price
  (`ThreadSummary.Subject`): the photo shows with the person's avatar on its corner, which keeps its presence dot; the
  title is cut short before the price, which wraps inside the row when it's too wide for its line; VoiceOver reads the
  price after the title, and offers Try Again if the photo fails to load (1886b05b1, 3cedadb34).
- **NamusKitUI:** what was checked about a person, and one status such as "Top rated", show after their name in
  conversation rows and conversation titles. Each kind shows once, and on a narrow line the status's words give way
  first (6c3225348).
- **NamusKitUI:** conversation rows take the app's own menu items, such as Report, shown after the row's actions and
  offered to VoiceOver (1886b05b1).
- **NamusKitUI:** `ReportForm.Reason(id:title:requiresDetails:)`, so only the reasons that ask for details need them,
  and `reportSheet(isPresented:title:question:reasons:report:)` and `reportSheet(item:title:question:reasons:report:)`,
  the kit's one way to show a report form in a sheet: on the kit's sheet surface, and not closed while a report sends.
- **NamusKitUI:** `OverflowMenu`, an ellipsis button that opens an app's menu of more actions, named "More Actions" by
  default.
- **NamusKitUI:** `StepFlowTemplate` takes `focus:` and `problems:`. Trying to go on from a step with fields in error
  shows what to fix and takes people to the first such field (VoiceOver to the summary), and `StepFlowProxy.finish(_:)`
  runs the last action only when the step allows it.
- **NamusKitUI:** stories play on by themselves. Each item shows for its `Story.Item.duration` (5 seconds by default, or
  a video's length) while its bar fills, then the next one shows, and each person's items slide in from the side the
  viewer moves towards. A finger held down, a reply being typed, VoiceOver, Switch Control, Reduce Motion or the app not
  being in front keeps it still, and `StoryViewer(isWaiting:)` holds an item that can't play yet, such as a buffering
  video (dc0ba6dc4, 4a146ea75).
- **NamusKitUI:** `CaptureMode` (photo, video), `CaptureControls(mode:)` with a Photo and Video choice under the
  shutter, and `ShutterButton(mode:)`: in video mode a tap starts a video and the next tap stops it (106b6b851,
  344c9cf2a, 86e8433fa).
- **NamusKitUI:** `previewMenu(isPresented:actions:)` and
  `previewMenu(isPresented:actions:reactions:reaction:onMoreReactions:)`: a long press opens a menu over a held item.
  The screen dims, the item lifts where it is (moving or shrinking only to fit), quick reactions show above it and the
  actions below it and below any reactions it shows, lined up with the item's own edge. A tap outside, Escape or
  VoiceOver's escape closes it, and a chosen action runs once the menu has gone (a0dd98355, 11c88be5d, c6038a8a3,
  1a6ec5430).
- **NamusKitUI:** `Theme.Opacities.backdropDimming`, the theme's dim behind anything laid over the screen, such as a
  held item's menu: 40% by default (e591ecaa4).
- **NamusKitUI:** an offer card for conversations, `OfferCard` with `OfferSummary`: the amount offered or countered and
  where the offer stands (waiting for a reply, countered, accepted, declined, withdrawn or expired), with Accept,
  Counter and Decline on the other person's open offer and Withdraw on your own. The buttons stack at the largest text
  sizes; VoiceOver reads the card as one group, such as "Offer, 4,500 rupees, waiting for a reply", with each answer its
  own button; and the log gets the answers chosen and the states shown, never the amount or what it's for.
  `OfferCardTokens` set the space between its parts, and `OfferSummary.fallbackText(for:price:locale:)` gives each
  step's plain text for phones that can't show the card, such as "Offered ₹4,500" or "Declined the offer" (e76aadf3a,
  a9bf3512f, 2ca2b9fed, b4f228c4e).
- **NamusKitUI:** `offerEntry`, a sheet to enter an amount to offer or counter. It refuses no amount or zero with a
  message under the field, stays open while the offer sends, closes once it went, shows a failure to try again, and
  never writes the amount to the log (2cc2fa1bd).
- **NamusKitUI:** the words added in this release are in Hindi, Tamil and Telugu as well as English: prices per period
  and renewal lines, the camera's Photo and Video modes, an address form's field names, and the offer card's and offer
  sheet's words.
- **NamusKitChatUI:** a message can carry a typed part the app defines, such as an offer: `MessageItem.part` exposes it,
  `ConversationModel.send(_:text:)` sends it with its fallback words, and a message with a part offers no Edit
  (4310611b9).
- **NamusKitChatUI:** offers in a conversation about a thing. People make an offer and accept, counter, decline or
  withdraw it on a card that shows whose turn it is and when it was accepted, declined, withdrawn or expired
  (`MessageRecord.Offer`, `OfferProgress`, `ConversationModel.makeOffer` and `respond`, and an offer policy the app can
  narrow). An offer that runs out shows as expired while the chat is open and can't be accepted any more. A card takes
  one answer at a time, and `makeOffer` and `respond` hand back the failure they leave, so a counter sheet stays open on
  a refused or failed counter. A counter can lapse at its own time (`respond`'s `expirationDate:`), and an answer never
  goes as a reply, leaving a reply the person started in the composer. A step that failed to send doesn't count: with
  one person, its card comes back and it's answered again from there, never resent; in a group, a step that reached
  someone counts, and Try Again sends it to the members it missed. An offer step offers no Delete for everyone, since
  withdrawing ends an offer (ca7d695e3, a0faab49c, 9cad89cdd, 08fcb1609, d24dcbeb3, 015339a7e).
- **NamusKitChatUI:** `ConversationError.notOpen`, left by a send while the conversation isn't open (ca7d695e3).
- **NamusKitChatUI:** its documentation's "Your own backend" section, a conversation service over an app's own server in
  the app's own identifiers, and the article "A conversation about a thing".
- **NamusKitChatsUI:** an app chooses which of the kit's filters the inbox bar offers (`InboxPolicy.standardFilters`)
  and adds filters of its own, shown between the kit's filters and the person's folders (`InboxModel.customFilters`)
  (8454cde29, 08a42d6d7).
- **NamusKitChatsUI:** mute a chat for 8 hours, 1 week or always, or a person across all their chats. A muted chat shows
  as muted, offers Unmute, and stops being muted by itself when a timed mute ends. Muted chats, whether muted on their
  own or through their person, leave the unread total and the badge but keep their own unread count; a reply to you in a
  muted group still counts.
- **NamusKitChatMessaging,** a new kit that puts NamusKitMessaging behind the two chat screen kits, so neither imports a
  backend: `MessengerConversationService`, a conversation screen's service over the messenger and its store;
  `MessengerInbox`, an inbox over the same store, named from the contacts and the groups' members, renamed as members
  join or leave while it's open, and naming a group that starts while it's open by its members at once, with mutes in
  NamusKitNotifications' `MuteList`, where a person's mute covers their chats about a subject but never a group they're
  in; and `MessageIndexer`, which keeps NamusKitSearch's index in step with the store. A step of an offer, in the
  messenger's offer kind or the app's own, which the app names once on the messenger, shows as an offer in the
  conversation and the inbox, and one in a newer format shows as its text (a9a7cdfcb, e03a1c760).
- **NamusKitListingsUI,** a new kit that shows listings with NamusKitUI's parts and draws no views of its own: listings
  as cards, filter facets, facts, quotas, request bars and chat rows; the posting form's model, which saves drafts by
  itself, shows each photo's upload with Try Again on one that failed, puts a removed photo back when Undo is tapped and
  lets the removal go when the person leaves the form while Undo still shows (3c10a3912), and shows a field's error only
  after the person leaves the field or tries to post; `SavedListingsModel`, behind the cards' hearts, which fill at once
  and go back with a short note when a save fails or the saved list is full; `ListingWords`, default words for listing
  states, the owner's moves, field names and problems, report reasons, saved-search alert frequencies and price periods,
  in English, Hindi, Tamil and Telugu, which an app replaces group by group; and a chat about a listing: one thread for
  each person and listing (`ListingSubjectForm`), the listing on top with Sold or its other state, Mark as Sold from the
  card's menu even offline (`ListingConversationActions`), and offers that follow the listing's rules for rounds, prices
  that take no offers and the answer window (`ListingOfferPolicy`). Recipes cover the posting form in steps, a field for
  each kind of attribute, saved hearts and chats about listings.
- **NamusKitCoreTesting:** `settle(isolation:)`, the settle window the kits' own tests wait out before checking that
  something didn't happen: it lets other work run for 10,000 turns of the caller's actor, without sleeping, and ends at
  once when the test is cancelled, such as by its suite's time limit (fb820b9d1).
- **NamusKitUIGallery:** samples of offer cards in every state and in a bubble, the offer entry sheet, thread rows about
  a subject, the marks after a person's name, the preview menu, provider verifications, capture modes, an address form's
  labels, money, area and year fields, labelled inputs, products and deals priced by a range or per period, a ring on a
  fill, a phone field with a fixed calling code, an allowance renewing a month out or valid until its last day, and a
  photo grid with room for 20; a store page's tabs are underlined, with a line that slides to the chosen tab (2e882face,
  67e7b0e27, 56d2aa19d).
- **The repository:** CI on GitHub's free runners for every pull request and push to `main`, weekly and on demand: the
  tools' tests, the publish guard over every tracked file and the String Catalog check on Linux; the whole suite on
  macOS, and on an iPhone simulator, which a pull request only builds for; and, once `relay/` holds its Go module,
  `go vet` and `go test` there with Go 1.26. CONTRIBUTING.md says what each job runs and how to run the same checks
  before you push (9e16a35be, fb5cc90ed, a69a47af2, 33a879112, 838107d17).

### Changed

- **NamusKitNostr:** it depends on NamusKitAPI now, for `BlossomClient`.
- **NamusKitMessaging:** a group's members come from the group itself, NamusKitGroups' store or the app's own
  `GroupMembership`. A member who joins or leaves is messaged, or not, at once, a member who was removed is still taken
  in only during the group's grace period, and sending in a group you're not in throws `MessagingError.notAMember`
  (c354a0d80, cf54ed19b).
- **NamusKitMessaging:** a message is named by its `Message.Key` (its conversation, author and ID) to react, edit,
  delete, resend, remove, load, page and mark read, so two people who happen to use the same ID never act on each
  other's messages (4bd60a81a).
- **NamusKitMessaging:** a message has a history date, which places it, beside the sender's date, which it shows: a
  reply from a phone whose clock is behind is listed after the message it answers. Messages are kept for as long as the
  app's retention counts from their arrival (`receivedDate`), not from the sender's clock, and one that arrives before a
  cutoff the app set in the future isn't acknowledged. Message stores move to schema v2 on first open, and to v3, for
  parts (605c97090, 37037cadf).
- **NamusKitMessaging:** `Message.ID` and `Conversation.Subject` take the kits' one identifier shape: `Codable` as their
  bare text, through the same check as their initialisers (an ID is 1 to 128 bytes), and a dictionary keyed by them is
  coded as an object. Text they refuse doesn't decode (7cb311454, b1f302ca7, 72362e856).
- **NamusKitMessaging:** `Conversation.ID` has a new case, `.about`, so a `switch` over it that lists every case needs
  it too (b1f302ca7).
- **NamusKitCallsRTC:** `PeerCallMedia.signals()` documents that a loop waiting for signals keeps the media in memory,
  so cancel the loop's task to release it (c57143364).
- **NamusKitNotifications:** a muted person's notifications and pushes are held back or arrive quietly in every thread,
  as a muted conversation's are (`Notifier`, `PushContentRewriter`; 4c520f77b).
- **NamusKitUI:** clear glass over photos and video dims the picture under it to 54%, so white words on it read at 4.5:1
  even on the brightest picture (30de38cd2).
- **NamusKitUI:** with Button Shapes on, everything a person acts on has at least a thin edge: text buttons are
  underlined, and borderless icon buttons get an edge (3c9708a9f).
- **NamusKitUI:** haptics play only on the person's own tap or activation, never on a change the app makes:
  `QuantityStepper`, a chip toggle such as a filter, `ActionTile`, `VoiceClipPlayer` and `ReactionPicker` (8d5a64025,
  ba2d8e465, 2df46334b).
- **NamusKitUI:** a price, and an auction's highest bid, roll to a new amount; with Reduce Motion on, the number changes
  in place (bad529f69).
- **NamusKitUI:** `ProductSummary.price` is a `Pricing`, so product and deal cards show a range, such as from ₹899 to
  ₹1,299, and a price per period, such as ₹15,000 a month; a discount shows only on a single price paid once (6a901febc,
  581f31580).
- **NamusKitUI:** a price range on a filter's quick chip or token shows in short form, with the currency symbol once,
  such as "₹1L – 3L"; VoiceOver still reads both amounts in full (afaed326f).
- **NamusKitUI:** `FormField`'s menu takes `FilterFacet.Option`, the kit's one option type; an option that isn't
  available shows disabled and can't be chosen (823535797).
- **NamusKitUI:** `CheckedField` shows its label above the field, as `FormField` does, with a separate optional prompt,
  and so do `DeliveryCheck`, `LocationPicker`'s postal code and `CouponField`. Its check, and so theirs, runs to its end
  even if the field goes, the answer shows only while the field does, and a check the app cancels ends quietly instead
  of leaving the spinner (3d0e61260, 4a52a3e80).
- **NamusKitUI:** `CouponField` is drawn by `CheckedField`: a refused code plays the warning haptic, the line under the
  field uses `CheckedField`'s symbols, the buttons are the regular size, and VoiceOver reads the app's message by
  itself. Apply, a refused code and a failed apply are logged under `ui.checked-field`; `ui.coupon-field` keeps Remove,
  "applied" and the coupon's reason (4a52a3e80).
- **NamusKitUI:** `BidPanel`'s amount field is a `FormField` value field, with the currency symbol beside the digits;
  its log moves from `ui.field` to `ui.form-field` (39915b4be).
- **NamusKitUI:** `AddressForm`'s phone number and `ReviewComposer`'s rating and photos log their validity under
  `ui.form-field` (a3a222f64).
- **NamusKitUI:** `ProviderCard` shows several checks, each with its words, and can explain each one from its badge or a
  VoiceOver action: it takes `verifications:` (f7c0f3040).
- **NamusKitUI:** a report form's send runs to its end even if the form goes, and a send the app cancels is no longer
  shown or logged as a failure.
- **NamusKitUI:** `SafetyMenu`'s button is called "More Actions" by VoiceOver and Voice Control, like every menu of more
  actions in the kit.
- **NamusKitUI:** `StepFlowTemplate` has a new first generic parameter, `Field`, which is `Never` for a flow with no
  fields.
- **NamusKitUI:** an action bar's busy button keeps its title beside a spinner, like every busy button in the kit.
- **NamusKitUI:** when a person chooses a page's action through VoiceOver, `PagedFeedTemplate` logs `menuItemChosen`
  with the action's place, as every kit menu does (c97022045).
- **NamusKitUI:** `Carousel` stops its own paging while its page in view holds a zoomed `ZoomableImage`, and only then;
  a zoomed photo comes back whole when it's swiped away and back to (c332ace76, 847b69077, 73298fdc2, 1cb1df120).
- **NamusKitUI:** the samples, pages and their sample data left NamusKitUI for NamusKitUIGallery, a target with no
  product, so an app that links NamusKitUI builds none of them and reaches only the kit's public API (1eb39cd96).
- **NamusKitUI:** buttons, menu items and actions have English names in title style, such as "Add to Cart",
  "Mark as Verified", "See All 4 Answers" and "Return to Call". VoiceOver and Voice Control use the same names, so a UI
  test that finds one by its English name needs the new one. Hints, states and questions keep sentence style
  (0750d508c, b9ddec6f1).
- **NamusKitChatUI:** the conversation model works in the app's own identifiers: the app's `ConversationService` hands
  over `ConversationRecord` and `MessageRecord` values, people are NamusKitCore's `PersonID`s, every message action
  takes a `MessageRecord.Key`, and `MessageItem.inReplyTo` is a `MessageRecord.Key?` (29e77f578, 850161c4d).
- **NamusKitChatUI:** it no longer depends on NamusKitMessaging, NamusKitIdentity or NamusKitSync. It builds with
  NamusKitCore, NamusKitUI and NamusKitMedia alone, and an app puts any backend behind `ConversationService`;
  NamusKitChatMessaging puts NamusKitMessaging there.
- **NamusKitChatUI:** messages are placed, days started and runs grouped by each message's place in history, so a sender
  whose clock runs behind no longer jumps above earlier messages; each bubble still shows the sender's time (b013281fd).
- **NamusKitChatsUI:** the inbox runs on an app's own backend. It reads conversations and messages by the app's own
  identifiers through an inbox service, a directory of people, groups and subjects, and a message search, and no longer
  builds in NamusKitMessaging, NamusKitContacts or NamusKitGroups; NamusKitChatMessaging puts them there (8454cde29).
- **NamusKitChatsUI:** a row is titled only by the name the app vouches for; a name a stranger gave themselves shows
  apart, and a person's checks and highlight come from the app (8454cde29).
- **NamusKitChatMessaging:** message search rebuilds its index once after the update, so it finds messages again, and
  two people who used the same message ID both show in results.
- **NamusKitContactsUI:** muting someone from their profile mutes their notifications too: `ContactProfileModel` takes
  the app's `MuteList` (0e3159a50).
- **NamusKitContactsUI:** someone who isn't a contact shows by the start of their fingerprint in contact requests,
  received invites and cards, with the name they gave kept apart: the inbox's rule, which a calls directory can now
  follow too (`PersonName`; d05833b23).
- **NamusKitApp:** when the app gives its mark, the start-up screen is the brand's colour edge to edge, with the mark or
  event art drawn large above an on-colour progress ring; VoiceOver still skips the mark (98ac14180).
- **NamusKitUIGallery:** sample phone numbers come from the fictional +44 7700 900xxx range, and the calling-code list
  starts with the UK; the samples, previews and examples in the documentation name invented people; and the sample data
  names no real scheme: the payment system is a neutral bank app with a payment ID, a profile's compatibility table uses
  made-up areas, and the read-receipts setting is found by "ticks". `SampleChatSubject` is now `SampleChatParty`, so
  "subject" means only what a conversation is about (bddce2e7c).
- **Hindi, Tamil and Telugu:** the kits' words in these languages are marked reviewed ("translated") in their String
  Catalogs, so the release gate's word check passes them. Each language was reviewed by an AI reviewer for meaning,
  naturalness, register, consistency and plural forms, and a second AI reviewer checked each change the first proposed
  before it was applied; no native speaker has reviewed them yet (d6851d376, fa17fcc58).
- **The repository:** the kits have versions from 0.1.0: install with `from: "0.1.0"`, or
  `.upToNextMinor(from: "0.1.0")` while the version is 0.x, instead of the `main` branch. From 0.1.0, public API is
  deprecated before it's removed, except in the three kits still marked as a draft (NamusKitLanguage,
  NamusKitRenderer and NamusKitRendererTesting), and the latest minor version gets security fixes.

### Removed

- **NamusKitMessaging:** `Conversation.isMuted`, its initialiser parameters, and `unreadCount(in:includingMuted:)`'s
  `includingMuted`: mute conversations and people with NamusKitNotifications' `MuteList`, which also decides what a
  badge leaves out. A store moving to version 2 drops the column (4a4ee3503).
- **NamusKitMessaging:** the methods that took a message's ID alone, and `markRead(in:through:)`: use the forms that
  take a `Message.Key` (4bd60a81a).
- **NamusKitMessaging:** `Conversation`'s participant list: a group's members come from its `GroupMembership`
  (c354a0d80).
- **NamusKitMessaging:** `removeMessages(sentBefore:in:)` and `loadMessages(in:sentSince:limit:)`: use
  `removeMessages(before:in:)` and `loadMessages(in:since:limit:)`, which go by the history date (605c97090).
- **NamusKitNotifications:** `MuteList.mute(_:until:)`: use `mute(_:for:)` with a `MuteLength` (717879fdf).
- **NamusKitUI:** `FilterFacet.RangeFormat`: a range facet takes a `NumberFormat`, with the same case names (`.number`,
  `.currency(code:)`, `.percent`, `.length`), so most code builds unchanged, and code that names the type writes
  `NumberFormat` (1b441ae5b).
- **NamusKitUI:** `FormField.Option`: use `FilterFacet.Option` (823535797).
- **NamusKitUI:** `PriceLabel(from:to:)`: use `PriceLabel(_:caption:emphasis:isAvailable:)` with a `Pricing`, which
  keeps its rules (ends in order, equal ends shown as one price, mixed currencies never drawn as a range) and adds
  periods (6a901febc).
- **NamusKitUI:** `ProviderCard`'s initialiser for a single verification: use `verifications:` (f7c0f3040).
- **NamusKitUI:** `ReportForm`'s and `SafetyMenu`'s `detailsRequired:`: mark the reasons that ask for details with
  `ReportForm.Reason(id:title:requiresDetails:)`.
- **NamusKitUI:** `CouponFieldTokens`' `buttonControlSize`, `appliedSymbol` and `rejectedSymbol`: a coupon field takes
  `CheckedField`'s size and symbols (4a52a3e80).
- **NamusKitUI:** `StoryViewer`'s `progress:`, now that the viewer keeps the time, and `onZoomChange(_:)`, now that
  `Carousel` follows its page's zoom itself (c332ace76).
- **NamusKitChatUI:** `MessengerConversationService`, now NamusKitChatMessaging's; `ComposerMode.messageID`, whose cases
  now carry a `MessageRecord.Key`; and `ContentKind(_:media:)` and `DeliveryStatus(_:)` for a NamusKitMessaging
  `Message`: use `ContentKind(_:media:)` with a `MessageRecord`, and the record's status (29e77f578, 850161c4d).
- **NamusKitChatsUI:** `InboxModel`'s initialiser over a NamusKitMessaging store: use NamusKitChatMessaging's
  `MessengerInbox`, whose `model` is an inbox over the messenger and its store; `MessageIndexer`, now
  NamusKitChatMessaging's; `MessagePreview(_:)` for a NamusKitMessaging `Message`: use it with a `MessageRecord`; and
  `MessageMatch.ID`: a match's `id` is its message's `MessageRecord.Key` (8454cde29).
- **NamusKitContactsUI:** `MuteStore`, `InMemoryMuteStore`, and `ContactProfileModel`'s `mute(for:)` with a `Duration`
  and `mute(until:)`: give the model NamusKitNotifications' `MuteList`, and use `mute(for:)` with a `MuteLength`
  (0e3159a50).

### Fixed

- **NamusKitCore:** a duration longer than an `Int64` of whole seconds, such as one a crafted media file's header can
  give, no longer stops the app when a kit converts it to milliseconds or seconds; it counts as the longest time instead
  (527d78ebf).
- **NamusKitAPI:** `SwitchableRoute` passes on the changes its direct and private routes signal, as
  `NetworkRoute.changes()` promises: each change while a session it handed out took that route since the last change, so
  a custom route's change is no longer lost inside a `SwitchableRoute` or `PrivateNetwork`'s `direct:` route
  (673431949).
- **NamusKitRealtime:** when the network route changes while a connection waits to retry or waits for a network, a
  socket still draining after a handover closes at once, instead of staying open on the old route for up to the drain
  time (501c6d3fa).
- **NamusKitRealtime:** the test sample in Getting Started waits for the connection before each step and hands over to
  the new network, instead of waiting forever (fd41ad714).
- **NamusKitMessaging:** an event of a kind this version doesn't know, naming a group, is answered only when the group
  admits its sender, so a stranger can't use it to learn that the identity is in use (4ac98eaf4).
- **NamusKitMessaging:** messages sent in a chat cleared up to a future date are kept and shown (4eb43399f).
- **NamusKitGroups:** `GroupStore.admitsMessage` admits a current member without reading the group's keys, so a member's
  messages still come in while the device's keys are locked (875d6599c).
- **NamusKitMedia:** a video whose file claims an impossibly long running time no longer closes the app while it reads
  the video, makes its preview picture or prepares it to send: one that claims to run longer than a year is refused as
  unreadable when its details are read, it's transcoded or a poster frame is taken (527d78ebf, 30b4a7106).
- **NamusKitMedia:** a video transcode cancelled after its frames were written, while the new file's details were
  being read, ends as cancelled and leaves no new file, instead of finishing and moving the file into place
  (0126d19bc).
- **NamusKitNotifications:** `MuteList`'s documentation recommends one store, protected until the first unlock, and says
  that mutes can't be read before it (46dc02ae3).
- **NamusKitSafety:** erasing data no longer stalls on check-ins a newer app version saved when the timer has no
  escalation scheduler: they're forgotten unread, and the wipe completes (ec1b1ba3e).
- **NamusKitAI:** `PromptTemplate`'s cap of 31 scalars per character also holds where removing a hidden control
  character joins the marks on either side of it, so no value can hide length in one long character (ab0438fa0).
- **NamusKitPurchases:** a purchase that arrives while the app is still handling another unlocks at once instead of
  waiting; purchases are still handled one at a time, in the order they came (d9a47088a).
- **NamusKitPlaces:** writes at one address take effect in the order they're made, however soon one follows another:
  `InMemoryAreaPostService` serves an edit made in the same second as the version it replaces, and a post published
  again in the second it was withdrawn, and a withdrawal right after an edit takes the edit down; before, the area could
  go on serving the older version (2b742aa7d).
- **NamusKitPlacesNostr:** relays keep an edit `NostrAreaPostService` makes in the same second as the version it
  replaces, instead of refusing it or keeping the older version, and a withdrawal right after an edit takes the edit
  down too (56a376f3e).
- **NamusKitListings:** a listing edited in the same second as its last change shows the edit, instead of the version
  before it, whose dropped photos had already come off the photo host (2b742aa7d).
- **NamusKitListings:** an `AreaListingService` made with `listingsCarryRegionCodes: false`, for an area whose listings
  keep no region code, answers a search by a region with no cells listings are filed in with
  `ListingsError.unsupported`, instead of reading everywhere and finding nothing (af0b3502f).
- **NamusKitListingsNostr:** an edit made in the same second as the version it changes is no longer refused with
  `ListingsError.notAllowed`, and the listing shows it (56a376f3e).
- **NamusKitListingsNostr:** a search by a region that isn't one of the geohash cells listings are filed in, of length 3
  to 6, is `ListingsError.unsupported` again, as a listing's event carries no region code, instead of an empty page
  (af0b3502f).
- **NamusKitUI:** a cart line whose earlier price came through a floating-point value no longer says its price went up
  or dropped while showing the same price (eb30ac484).
- **NamusKitUI:** choosing a language in the voice search overlay runs that language only, and nothing runs if it's no
  longer offered (c97022045).
- **NamusKitUI:** a save toggle drawn as a symbol, such as a heart or a star, bounces only when the person taps it, not
  when the app fills it in, for example as saved items load (8f7297673).
- **NamusKitUI:** a countdown button such as Resend code finishes what was tapped even if the person leaves the screen
  while it works; before, leaving could cancel it, and the code might not go (9c376c911).
- **NamusKitUI:** `QuotaMeter` shows a renewal more than a day away as its date, such as "Renews on 5 Jan", in place of
  a clock to the second such as 719:59:59, and counts down only in the last day; `Quota.limited` gains `endDate`, shown
  as "Valid till 5 Jan" (0c3cd6768).
- **NamusKitUI:** `FilterSheet`'s Clear All clears only the facets the sheet shows, and a sheet of one facet shows no
  two-pane rail (dedf9e092).
- **NamusKitUI:** a `PhotoSlotGrid` with a large maximum, such as 20, ends at its add slot in place of rows of empty
  slots (bbbde613c).
- **NamusKitUI:** in a row of suggestion chips, VoiceOver's focus stays on a suggestion as the suggestions change, such
  as the quick replies after each message; before, it stayed on a position whose words had silently changed (27a00629e).
- **NamusKitUI:** applying or removing an offer in a `PromotionList` finishes even if the person leaves the list; a
  failure is still logged, and isn't announced over another screen (a48cffaf7).
- **NamusKitUI:** `ProductCard`'s plus button can be reached by VoiceOver, Voice Control ("Tap Add to Cart") and Full
  Keyboard Access as a button of its own, reads "In progress" while the app updates the cart, and the card no longer
  offers a second "Add to Cart" among its VoiceOver actions (02bd00c89).
- **NamusKitUI:** a verification kind given twice to a request row, profile card or profile tile shows once (6c3225348).
- **NamusKitUI:** in a photo carousel, after leaving a zoomed photo with the page dots, the next photo can be swiped
  again (c332ace76).
- **NamusKitUI:** a `Bubble` offers Reply once, where VoiceOver reads it, on a poll, voice message or file; a poll
  offered it twice (079ff6dba).
- **NamusKitUI:** a `SharedContactCard` holds controls only while it offers actions, so a person's own card, or one with
  no actions, reads as one item with its time, Try Again and Reply (35add3d1b).
- **NamusKitUI:** an action bar whose summary, such as a price, the app hides behind a condition gives its buttons the
  bar's full width, as a bar with no summary does.
- **NamusKitUI:** a person's safety menu no longer shows a stray divider above Report and Block when the app hides its
  own actions behind a condition.
- **NamusKitUI:** in a list where people choose rows while editing, the rows they tap are selected and reach the app,
  and those the app already holds show as chosen; before, nothing was selected (83153dca3).
- **NamusKitUI:** `BidPanel` takes a bid equal to the minimum when the two amounts differ only by rounding (39915b4be).
- **NamusKitUI:** adding a bundle of items to the cart finishes even if the person leaves the screen while it's adding,
  and never adds the bundle twice (403b08ac8).
- **NamusKitUI:** after Change on a delivery check, when the app switches to another saved address and back, the first
  address shows its delivery answer again instead of asking for the check again (52a9ae80c).
- **NamusKitUI:** `CouponField` tells VoiceOver when the app turns an applied code into a refused one outside a check,
  such as when a cart falls below the code's minimum: the kit's reason is announced once, or VoiceOver moves to the
  app's own message, and no haptic plays (c09f70597).
- **NamusKitChatUI:** when two people's messages in one conversation share an identifier, both show, and each is edited
  and removed on its own; a reply quotes the first in history of the messages with the identifier it names (9348122de).
- **NamusKitChatsUI:** an unnamed group of more than four people is titled with its first four names and how many
  others, instead of as if it had four, and with one more, "and 1 other", in every language the kits ship (b7c820bc3).
- **NamusKitChatsUI:** a contact without a photo has the same avatar colour in the chat list as in the conversation and
  on other screens.
- **NamusKitApp:** `AppModel.stop()` waits for a module whose start ran past its time limit and ended while the app was
  stopping, so it returns only once that module has stopped too; before, that module was stopped after `stop()` had
  returned (27b05f15e).
- **Hindi, Tamil and Telugu:** 281 translations in NamusKitUI, NamusKitApp, NamusKitCallsUI, NamusKitChatsUI,
  NamusKitContactsUI, NamusKitListingsUI, NamusKitPlacesUI, NamusKitRenderer and NamusKitSettingsUI are corrected for
  meaning, natural wording and spelling, such as Hindi's एँ ending, Tamil case endings joined to the name or number
  before them, Telugu's లో joined to the number before it, and Telugu's ళ్ల (d7fab4af9, 284363384, 3a7765c4f,
  6ee5caa49).
- **The repository:** the documentation website builds again: its landing page lists only the kits that are library
  products in `Package.swift`, so the component gallery and the UI tests' harness no longer stop the build.

[Unreleased]: https://github.com/noidme-git/NamusKit/commits/main
