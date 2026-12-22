# Logging

Turn on the kit's logs to see what people did with its views, what the views showed, and what failed.

## Overview

The kit's views write to NamusKitCore's `Log`: the same log, with the same redaction and levels, as the rest of an
app. Until an app gives them one, they write nothing and build no messages, so logging costs nothing while it's off.

### Turn the logs on

Make a log once, and give it at the root of each scene with `log(_:)`, outside `.theme(_:)` so the theme's own entries
are written too:

```swift
@main
struct ExampleApp: App {
    private let theme = Theme.glass(brand: Brand(accent: 0x6B4FD8))
    private let log = Log(
        category: "app",
        sink: SystemLogSink(subsystem: "com.example.app"),
        minimumLevel: .notice
    )

    var body: some Scene {
        WindowGroup {
            ContentView()
                .theme(theme)
                .log(log)
        }
    }
}
```

The minimum level decides how much is written: `.notice` keeps screens and problems, `.info` adds what people do,
and `.debug` adds every change of state, for a debug build. Apply `log(_:)` again where a part of the app writes to
another log, such as one with a lower minimum level; the nearest one wins.

A view never redraws for its log: the log is handed down once, and the views read it only when something happens.

### Categories

Each view writes on a copy of the log, under a category of its own: "ui." and its name, in lower case.

| Category | Written by | Entries |
|---|---|---|
| `ui.theme` | `.theme(_:)` | `installed` and `changed`, with the theme's density, motion and haptics |
| `ui.theme` | `componentTokens(_:_:)` | `overridden` and `overrideChanged`, with the component a part of the app draws its own way, never the values |
| `ui.chip` | ``ChipToggleStyle`` | `toggled` when a person taps it, `changed` whenever its value changes |
| `ui.icon-button` | ``IconButton`` | `tapped`, with its style and role |
| `ui.field` | `fieldSurface(isFocused:isInvalid:)` | `focusChanged`, `invalid` when it turns or shows up invalid, `valid` when it's valid again |
| `ui.banner` | ``Banner`` | `appeared`, `changed` and `disappeared`, with its tone, parts and when it announces itself; `announced` at debug, with whether it spoke its title; `closed` when a person closes it |
| `ui.tip` | ``TipCardStyle`` | `shown` at debug as a tip shows, with its identifier redacted; `actionTapped`, with the action's place among the tip's actions, and `dismissed` when a person closes it; its close button writes its own tap under `ui.icon-button`; never the tip's words or its image |
| `ui.empty-state` | ``EmptyState`` | `appeared`, `changed` and `disappeared`, with its parts |
| `ui.countdown` | ``CountdownText``, ``Countdown`` | `appeared` and `phaseChanged`, with its phase: `running`, `endingSoon` or `ended`; `announced` at debug, with the phase a ``Countdown`` posted an announcement for |
| `ui.verification-badge` | ``VerificationBadge`` | `explainTapped`, with the kit's kind, or `custom` and the redacted identifier |
| `ui.concealed` | `concealed(_:label:)`, and ``FactRow``, which draws a concealed value through it | `concealment`, from and to `concealed` or `shown`, whenever it changes |
| `ui.autoplay` | `autoplaysWhenVisible(_:)` | `allowed` at debug, each time whether a video may play by itself changes: `isOn=true`, or `isOn=false` with why, `outOfView`, `settings` or `pausedByPerson`; never which setting holds it, or the video |
| `ui.symbol-toggle` | ``SymbolToggleStyle`` | `toggled` when a person taps it, `changed` whenever its value changes |
| `ui.qr-code` | ``QRCodeImage`` | `drawn`, `tooLong` when the string doesn't fit a code, `drawFailed`, once for each string; `copied` when someone copies it; never the string or its length |
| `ui.selection-mark-toggle` | ``SelectionMarkToggleStyle`` | `toggled` when a person taps it, `changed` whenever its value changes, with `isMixed=true` while it stands for values some of which are on |
| `ui.rating-picker` | ``RatingPicker`` | `valueChanged` at debug whenever the rating changes; `rated`, with the stars and how (`tap`, `drag`, `accessibility` or `keyboard`), and `cleared` when a person changes it |
| `ui.page-indicator` | ``PageIndicator`` | `pageChanged` at debug whenever the page changes; `dotTapped` for a tap that steps a page toward it, `scrubbed` for a drag that ends on another page, or `adjusted` with `accessibility` or `keyboard`, with the page a person goes to |
| `ui.step-progress` | ``StepProgress`` | `currentChanged` at debug, with the step's number and status, as the task moves on or fails, and as it's announced; `stepTapped`, with the number of a step a person goes back to |
| `ui.shipment-timeline` | ``ShipmentTimeline`` | `shown` at notice as it appears, with the number of the latest stage reached and its status, or `none`; `problemShown` at warning, with the number of the stage whose problem shows as it shows; `helpTapped` at info; its stages write their own under `ui.status-timeline`, and its problem's banner under `ui.banner`; never the arrival, the stages' words or the problem's |
| `ui.status-timeline` | ``StatusTimeline`` | `currentChanged` at debug, with the latest step's number and status, as it's announced; `expanded` and `collapsed`, with the number of the step whose details a person shows or hides; `showAll` at info, and `revealed` at debug, with how many older steps it revealed |
| `ui.section-header` | ``SectionHeader`` | `actionTapped` when a person taps its action |
| `ui.expandable-text` | ``ExpandableText`` | `expanded` and `collapsed` when a person shows the words whole or cuts them again; never the words |
| `ui.location-line` | ``LocationLine`` | `tapped`, with the status it showed: `set`, `notSet`, `detecting` or `notServiceable`; never the place or the app's words |
| `ui.disclosure-row` | ``DisclosureRow``, and a `DisclosureGroup` in ``DisclosureRowStyle`` | `expanded` and `collapsed` when a person opens or closes it; never its title or content |
| `ui.quantity-stepper` | ``QuantityStepper`` | `incremented`, `decremented` and `removeTapped`, with how (`button` or `accessibility`); `atMaximum` and `atMinimum` at warning, for a step refused at either end, and `refused` at warning, with `reason=updating`, for a step or a remove asked for while the app updates it; `value` at debug, with the quantity as `n`, whenever it changes, and `updating` at debug, with `isOn`, as the app starts or stops |
| `ui.range-slider` | ``RangeSlider`` | `adjusted`, with the thumb (`lower`, `upper` or `value`) and how (`drag`, `keyboard` or `accessibility`), once a value settles; `atMaximum` and `atMinimum` at warning, with the thumb, for a step refused at a bound or against the other thumb; `settled` at debug, with the quarter of the range, 1 to 4, each value settled in; `cancelled` at debug, with the thumb, for a drag the system took; never a value |
| `ui.sort-menu` | ``SortMenu`` | `opened` as its menu opens, where the platform builds the menu then; `chosen`, with the order's position as `index`, or `listed=false` for an order it doesn't list; `selection` at debug, the same way, whenever the order changes, by a person or by the app; never an order's words or identifier |
| `ui.histogram-row` | ``HistogramRow`` | `tapped` and, at debug, `selected`, with its bucket; never its words, count or share |
| `ui.card-stack` | ``CardStack`` | `swiped` at info, with the direction, the meaning, whether a drag, VoiceOver or the app swiped, and the card's identifier redacted; `undone` at info, the card redacted; `undoUnavailable` at warning; `emptied` at notice; `dragBegan`, `thresholdCrossed` with its direction, `returned` and `prefetchRequested` with the cards left, at debug |
| `ui.swipe-action-bar` | ``SwipeActionBar`` | `actionTapped`, with its kind, or `custom` and the redacted identifier; `enabled` at debug when a button turns on or off; `quota` at debug when a button's allowance moves between `some`, `none` and `unlimited`, never the count |
| `ui.search-field` | ``SearchField`` | `submitted`, with the search's length, and `cleared`; `accessoryTapped`, with the accessory's place among the field's; `opened`, from the button form; `focusChanged` and `submitting`, as the app starts or stops searching, at debug; never the words or an accessory's name |
| `ui.search-suggestion-row` | ``SearchSuggestionRow`` | `chosen`, with its kind and place; `filled`; `recentDeleted`, with `source=gesture` for a swipe or `source=accessibilityAction` for the named action; never the words |
| `ui.toast` | `toast(item:edge:duration:content:)` | `shown`, with its edge and whether it has an action, and `dismissed`, with why, at notice; `actionTapped`; `announced` at debug |
| `ui.code-field` | ``CodeField`` | `filled` at debug, with how many characters of how many; `pasted`; `completed`; `invalid` at warning; never the code |
| `ui.copyable-text` | ``CopyableText`` | `copied`; never the string |
| `ui.address-card` | ``AddressCard`` | `editTapped` and `deleteTapped`; `menuItemChosen`, with the app's item's place in the menu; never the address, its instructions, or an item's words or identifier. The ``ChoiceGroup`` it's chosen in writes the choice |
| `ui.coupon-field` | ``CouponField`` | `applyTapped` and `removeTapped`; `status`, `checking` or `applied`, at debug; `rejected` at warning, with the kit's reason; `applyFailed` at error, with the error's summary; never the code or the app's message |
| `ui.number-pad` | ``NumberPad`` | `entered` at debug, with how many digits; `lockChanged` at debug, as the keys lock and come back; `deleteTapped`, `biometricsTapped` and `completed`; `rejected` at warning; never the digits |
| `ui.poll-option-row` | ``PollOptionRow`` | `tapped`, with the option's place; `chosen` at debug as the person's choice changes; never the words or the votes |
| `ui.suggestion-chips` | ``SuggestionChips`` | `shown` at debug, with how many; `chosen`, with its place; never the words |
| `ui.tab-strip` | ``TabStrip`` | `chosen` at info, with the place of the tab a person chooses; never a tab's title or count |
| `ui.hold-to-confirm-button` | ``HoldToConfirmButton`` | `holdBegan` and `holdCancelled`, with how far in quarters, at debug; `confirmed`, with `hold` or `accessibility`; never its title |
| `ui.quota-meter` | ``QuotaMeter`` | `shown` at debug, with `some`, `none` or `unlimited`, as it appears and changes; `exhaustedShown` at warning; never the noun, the counts or the date |
| `ui.inline-notice` | ``InlineNotice`` | `actionTapped` when a person taps its action; never its words |
| `ui.typing-indicator` | ``TypingIndicator`` | `shown`, `hidden` and `announced` at debug; never who is typing |
| `ui.reaction-strip` | ``ReactionStrip`` | `tapped`, with the reaction's place and whether it's the person's own; `overflowTapped`; never the emoji or the counts |
| `ui.reaction-picker` | ``ReactionPicker`` | `chosen`, with the choice's place, `removed` and `moreTapped`; never the emoji |
| `ui.voice-clip-player` | ``VoiceClipPlayer`` | `playTapped`, `pauseTapped` and `retryTapped`, with how (`tap` or `accessibility`); `seeked`, with a band of where it went; `rateChanged`, as a percentage; `stateChanged` at debug; `loadFailed` at warning; never the clip or its length |
| `ui.transfer-overlay` | ``TransferOverlay`` | `downloadTapped`, `sendTapped`, `cancelTapped` and `retryTapped`; `stateChanged` at debug, a moving transfer once for each quarter; never the file or its size |
| `ui.send-button` | ``SendButton`` | `sendTapped`, `saveTapped` and `scheduleRequested`; `recordStarted`, with how, `recordLocked`, `recordSent` and `recordCancelled`, with why (`slid`, `dismissed`, `tooShort` or `system`); `tooShort` and `touchCancelled`, a recording whose touch the system took, at warning; `pressAbandoned`, a press that slid off or was taken, at debug; never what's sent |
| `ui.jump-button` | ``JumpButton`` | `tapped`, with whether there were new items; never how many |
| `ui.action-tile` | ``ActionTile`` | `tapped`; for a toggle, `toggled` when a person taps it, `changed` whenever its value changes; for a tile that chooses, `chosen` at info, with the choice's position in its menu; never its word. Its picture writes its loads under `ui.loaded-image` |
| `ui.call-row` | ``CallRow`` | `tapped`, with the call's identifier redacted, and `infoTapped`; never the name, the date or the length |
| `ui.ongoing-bar` | ``OngoingBar`` | `appeared`, `changed` and `disappeared` at notice, with its time, `running`, `paused` or `none`, and whether it can stop; `returnTapped` and `stopTapped` at info; never its words |
| `ui.phone-field` | ``PhoneField`` | `codeTapped` when a person taps the calling code; `focusChanged`, `invalid` and `valid` as a field's are; never the number or the code |
| `ui.form-field` | ``FormField`` | `focusChanged` and `valid` at debug; `invalid` at warning, with its reason (`missing`, `format`, `tooShort`, `tooLong`, `mismatch`, `unavailable` or `other`); `overLimit` at warning and `withinLimit` at debug; `revealToggled` when a person shows or hides a secure field; `chosen` at info, with the option's place from 0, as a person chooses one from a menu field; never the label, what's typed, its length, an option or the error's words |
| `ui.cooldown-button` | ``CooldownButton`` | `phaseChanged` at debug, with `cooling`, `ready` or `working`; `tapped`; never its title or the time left. While it cools down, its ``CountdownText`` writes `appeared` under `ui.countdown` too, each time the button appears |
| `ui.footnote` | ``Footnote`` | `learnMoreTapped`; `sheetShown` and `sheetDismissed` at notice |
| `ui.gated-content` | ``GatedContent`` | `appeared`, `changed` and `disappeared` at notice, with its state and reason; `actionTapped`, with the reason; never the message or the content |
| `ui.loaded-image` | ``LoadedImage``, and an avatar's `photo(_:)` | `loading` at debug, with the reference redacted, and `loaded` at debug, with how long it took in milliseconds; `previewFailed` at debug; `loadFailed` at warning, with the error's summary; `retryTapped`, from its own button or from Try Again on the thumbnail, quote, link card or notification row it's drawn in; `fallback` at notice where no loader was given; never the reference, its label or the name |
| `ui.action-bar` | ``ActionBar`` | `primaryTapped` and `secondaryTapped` at info; `overflowChosen` at info, with the place of the leading action chosen in its menu; `loading` at debug, on or off, as it starts and stops; `disabledShown` at debug, with the action, `primary` or `secondary`, and whether the app said why, as it shows an action disabled; its leading icon buttons write their taps under `ui.icon-button`, and the app's own primary its own; never its words, the reasons' or the summary's |
| `ui.disabled-reason` | `disabledReason(_:)` | `shown` at debug, each time a reason shows under a control; never its words |
| `ui.sponsored-mark` | ``SponsoredMark`` | `explainTapped` when a person taps its information button |
| `ui.link-confirmation` | `confirmsOpeningLinks(_:)` | `asked` at notice, with whether the host is in another alphabet and whether the address names a user; `opened`, with whether it asked, and `cancelled` at info; `refused` at warning for a link that isn't a web link; a link tapped inside two confirmations is decided, and written, once, by the inner one, as the stricter of the two says; never the address or the host |
| `ui.threshold-note` | ``ThresholdNote`` | `reached` and `belowAgain` at debug; never the sentence, an amount or the progress |
| `ui.completeness-card` | ``CompletenessCard`` | `shown`, `changed` and `disappeared` at debug, with the quarter it shows, 0 to 3, or 4 once complete; `nextStepTapped`; never the value or the next step's words |
| `ui.data-table` | ``DataTable`` and so ``ComparisonTable`` | `shown`, `changed` and `disappeared` at debug, with how many rows and columns; `rowTapped`, `unitChanged` and `columnRemoved`, with the index; never a title, a cell or a thing compared |
| `ui.place-row` | ``PlaceRow`` | `chosen`, with the row's index; never the name, the address, the distance or the identifier |
| `ui.shared-contact-card` | ``SharedContactCard`` | `opened`, and `actionTapped` with its kind (`message` or `add`); never the name or the line under it |
| `ui.shutter-button` | ``ShutterButton`` | `photoTapped`; `videoStarted`, with whether a hold (`gesture`) or the named action (`accessibilityAction`) started it; `videoStopped`, with `source=app` where the app stopped the video by setting `isRecording` to false |
| `ui.theme-picker` | ``ThemePicker`` | `chosen`, with the family, and `appearanceChosen`, with the mode; the samples of each family write no theme change |
| `ui.security-code-card` | ``SecurityCodeCard`` | `changedShown` at warning as a changed code shows; `scanTapped`, `copied` and `markedVerified`; never the code or what the QR code holds |
| `ui.choice-group` | ``ChoiceGroup`` | `chosen` and `cleared`, with the row's index; `selection` at debug, with the chosen identifier redacted, or `none`, or how many where several may be chosen; `disabledShown` at debug, with the index of a row shown disabled; `expanded` at debug, with the index of a chosen row whose content opens under it; never a row's words, its reason or its content |
| `ui.fact-list` | ``FactList`` | `showAll`, and `revealed` at debug, with how many facts or lines it revealed; never a label, a value or a line |
| `ui.price-breakdown` | ``PriceBreakdown`` | `shown`, `changed` and `disappeared` at debug, with how many lines; `detailsToggled`, with whether the lines show; never a label or an amount |
| `ui.rating-breakdown` | ``RatingBreakdown`` | `writeTapped`; each bar writes its own taps under `ui.histogram-row` |
| `ui.swatch-picker` | ``SwatchPicker`` | `chosen`, with the swatch's index, and `showAll`; `selection` at debug, with the index or `none`, and `unavailableChosen` at debug, with the index of a choice that's out of stock; never a name |
| `ui.filter-bar` | ``FilterBar`` | `filtersOpened`, `tokenRemoved`, with the token's index, and `clearedAll`, with how many applied; `appliedCount` at debug, as the bar shows and as it changes; never a facet, an option or a title |
| `ui.carousel` | ``Carousel`` | `settled` at debug, with the page's index, each time it comes to rest on another page, and `swiped`, with the index, where a person swiped there; where it moves on by itself, `autoAdvance` at debug, each time whether it does changes: `isOn=true`, or `isOn=false` with why, `paused`, `swiped`, `indicator` or `settings`, never which setting; `paused` and `played` at info, for its Pause and Play button; its indicator writes its own under `ui.page-indicator`, and its button its taps under `ui.icon-button`; never what's on a page |
| `ui.quote-block` | ``QuoteBlock`` | `tapped`, where a person jumps to the original; never the author or the words |
| `ui.quote-bar` | ``QuoteBar`` | `closed` at info, with what the bar was for: `reply`, `edit` or `comment`; never the quote's author or words |
| `ui.person-title` | ``PersonTitle`` | `tapped` at info; never the name or the line under it |
| `ui.link-card` | ``LinkCard`` | `tapped`, which asks before the link opens, and `removed`; the question writes its own under `ui.link-confirmation`; never the address, the host or the page's words |
| `ui.media-thumbnail` | ``MediaThumbnail`` | `opened`, with its kind, and `viewOnce=true` for a view-once item; its image and its transfer overlay write their own; never the image or what it shows |
| `ui.media-controls` | ``MediaControls`` | `playTapped`, `pauseTapped`, `retryTapped`, `seeked` with the band of where it went, `muteToggled` on or off and `pictureInPictureTapped`; `stateChanged` at debug and `playbackFailed` at warning; its buttons and its position write their own; never what plays, its exact position or its length |
| `ui.option-search-list` | ``OptionSearchList`` | `shown` at notice, with how many options it has; `toggled` with the option's index among the app's options and on or off, `exclusiveChosen` with the index of one that stands alone, and `cleared` with how many "Clear all" cleared; `limitReached` at warning, and `unsearchable` at warning, as it appears and as that changes, with how many options that don't stand alone have no words to be found by; `chosenCount` at debug, and `nothingFound` at debug for a search that found nothing; its search field writes its own; never an option's words or identifier, or what was typed |
| `ui.people-picker` | ``PeoplePicker`` | `shown` at notice, with how many people it has; `toggled` with the person's index among the app's people and on or off, `removed` with the index of one taken out with the button on their face, and `cleared` with how many "Clear all" cleared; `limitReached` at warning, and `unsearchable` at warning, as it appears and as that changes, with how many people have no words to be found by, an empty name and no others; `chosenCount` at debug, and `nothingFound` at debug for a search that found no one; its search field and its faces' photos write their own; never a name, an identifier, or what was typed |
| `ui.thread-row` | ``ThreadRow`` | `opened` at info, with the conversation's identifier redacted; `swipeAction` at info, with the action's kind and whether a swipe or its name chose it; `contextAction` at info, with the action's kind; its picture's loads write their own; never its name, its words, or who it's with |
| `ui.report-form` | ``ReportForm`` | `shown` at notice, with how many reasons; `submitTapped` and `submitted`; `submitting` at debug; `detailsMissing` at warning; `submitFailed` at error, with the error's kind; its reasons, its field and its bar write their own; never the reason chosen or the details |
| `ui.permission-prompt` | ``PermissionPrompt`` | `shown` at notice, with the status it shows with; `statusChanged` at debug, from and to; `continueTapped`, and `settingsTapped` with the status; its note and its bar write their own; never what it's for or the app's words |
| `ui.notification-row` | ``NotificationRow`` | `opened` and `deleted`, with the entry's identifier redacted; its thumbnail writes its own loads, and a person asking to try again; never its words, who it's about or when |
| `ui.zoomable-image` | ``ZoomableImage`` | `shown` and `dismissed`, with how (a swipe, VoiceOver's escape or the Escape key), at notice; `zoomed` with its band and how (a pinch, a double tap, VoiceOver or a key), where a zoom changed band; `scale` at debug with the band a pinch settled in; its image writes its own loads, and a person asking to try again; never the picture or its exact magnification |
| `ui.promotion-tile` | ``PromotionTile`` | `opened` at info, with the tile's place in its row, as a tap opens the app's list of offers; never its words, an offer's code or an amount |
| `ui.delivery-promise-line` | ``DeliveryPromiseLine`` | `shown` at debug, with how many options it shows and whether a cut-off shows with them, as it appears and as either changes; its countdown writes its own phases; never a date, a fee, a place or the app's words |
| `ui.product-card` | ``ProductCard`` | `appeared` at debug and `opened` at info, with the product's identifier redacted; `saveToggled` at info, on or off; `quickAdded`, `quantityChanged`, up or down, and `explainTapped` at info; each action with whether its control, the card's menu or VoiceOver's action asked; `menuItemChosen` at info, with the app's item's place in the menu; its photo, colours, heart and stepper write their own, and the app's accessory its own; never the product's words, price, stock or quantity, or an item's words |
| `ui.cart-row` | ``CartRow`` | `savedForLater`, `movedToCart`, `removed` and `variantTapped` at info, `actionTapped` and `addOnRemoved` at info, with the place of the app's action or of the extra among the line's, and `chosen` at info, as a person turns a line's checkbox in the cart, with whether the line is chosen now, each with the line's identifier redacted; `outOfStockShown` at warning, with whether it's sold out, not sold here or not on sale yet; `priceChangedShown` at debug, with the way the price went; `issueShown` and `limitShown` at debug, once each time what stops a line being ordered, or the app's words about its limit, show; its stepper writes the quantity's changes, its photo its loads and its delivery what it shows; a line of an order writes only `issueShown`, and the ``ChoiceGroup`` it's chosen in writes the choice; never the line's words, options, price or identifier |
| `ui.variant-picker` | ``VariantPicker`` | `chosen` at info, with the option's position and its dimension's, and `cleared` with the dimension's; `sizeChartTapped` at info; `unavailableChosen` and `missingRequired` at warning, with the dimension's position; its swatch pickers and chip groups write their own taps; never a name or an identifier |
| `ui.delivery-check` | ``DeliveryCheck`` | `changeTapped` at info; `result` at info as each check ends, with whether it delivers and takes payment on delivery; its field writes the checks under `ui.checked-field`; never the postal code |
| `ui.checked-field` | ``CheckedField`` | `submitted` at info, as a person submits a value; `accepted` at info, as the app takes it; `rejected` at warning, with the message's reason and whether the app's `rule` or its `check` refused it; `failed` at error, with the error's summary; never the value, its length or the app's words |
| `ui.review-row` | ``ReviewRow`` | `helpfulToggled` at info, on or off, `photoOpened` and `videoTapped` at info, with the photo's or video's index, and `reportTapped` at info, each with the review's identifier redacted; its words, chip, photos and zoom write their own; never the review's words, its writer, its variant or its photos |
| `ui.facet-section` | ``FacetSection`` | `changed` at debug, each time the facet's choice changes, and a range's once a person's move of its slider settles, never for each step of a drag; `cleared` at info; `toggled` at info, as a person turns a toggle facet's switch, with whether it's on; `listShown` and `listDismissed` at notice, as a searchable facet's long list shows and goes; each with the facet's identifier redacted; its heading, chips, slider, ratings and list write their own; never a title, an option or a value |
| `ui.filter-sheet` | ``FilterSheet`` | `appeared`, `changed` and `disappeared` at notice, with how many facets it offers; `applied` at info, with how many facets have a choice; `clearedAll` at info; `resultCount` at debug, with the count it opens with and each new one; `zeroResults` at warning, the opening count's too; never the facets' titles or what's chosen |
| `ui.preference-form` | ``PreferenceForm`` | `appeared`, `changed` and `disappeared` at notice, with how many facets it offers; `mustMatchToggled` at debug, with the facet's identifier redacted and whether it's on; `saveTapped` and `saved` at info; `saveFailed` at error, with the error's summary; never the facets' titles or what's chosen |
| `ui.product-gallery` | ``ProductGallery`` | `thumbnailTapped` and `videoTapped` at info, with the picture's index; `fullScreenShown` at notice, with the index, and `fullScreenDismissed` at notice; its pages, indicator, pictures and zoom write their own; never a picture's identifier or what it shows |
| `ui.request-action-bar` | ``RequestActionBar`` | `tapped` at info, with the action's name, and `declineConfirmed` and `declineCancelled`; `status` at debug, with where the request stands, as it appears and as it changes; `failed` at error, with the action's name and the error's kind; never who the request is with |
| `ui.request-row` | ``RequestRow`` | `opened` at info; `tapped` at info, with the action's name; `declineConfirmed` and `declineCancelled` at info; `failed` at error, with the action's name and the error's kind; each with the person's identifier, redacted; never the name, the words, the app's warning or when it came |
| `ui.profile-tile` | ``ProfileTile`` | `opened` at info, with the profile's identifier redacted; never the name, the presence, the distance or the app's message. A hidden tile's ``GatedContent`` writes under `ui.gated-content`, the time left under `ui.countdown`, and the photo's loads and VoiceOver's Try Again under `ui.loaded-image` |
| `ui.safety-menu` | ``SafetyMenu`` | `chosen`, `confirmed`, `cancelled` and `completed` at info, with the action's name, `report` or `block`; `failed` at error, with the action's name and the error's kind; never the person's name, the reason or the details |
| `ui.profile-photo-gallery` | ``ProfilePhotoGallery`` | `halfTapped` at info, with the side, `leading` or `trailing`; never what's in a photo |
| `ui.profile-section` | ``ProfileSection`` | `requestTapped` at info, with how many facts are hidden; never the title, the words or a fact |
| `ui.call-controls` | ``CallControls`` | `tapped` and `toggled` at info, with the control's name and, for a toggle, what it turns to; `audioOutputChosen` at info, with the place's position in the menu; `hidden` and `shown` at debug; never the app's words or a place's identifier |
| `ui.participant-grid` | ``ParticipantGrid`` | `layout` at debug, with how many tiles and the arrangement, `oneToOne`, `grid` or `focused`, as it appears and as that changes; `pinned` at info, with the tile's position, and `unpinned` at info; `selfMoved` at info, with the corner your tile moved to; never a name or an identifier |
| `ui.profile-card` | ``ProfileCard`` | `appeared` at debug and `expandTapped` at info, each with the profile's identifier redacted; never the name or what the card shows |
| `ui.recording-bar` | ``RecordingBar`` | `appeared` and `changed` at debug, with the phase, `held`, `locked` or `paused`, and `disappeared`; at info `deleteTapped`, `pauseTapped`, `resumeTapped` and `sendTapped`, Send with the band of the length; never the recording, its levels or its exact length |
| `ui.composer` | ``Composer`` | `focusChanged` at debug, as every field writes it; `accessory` and `recording` at debug, shown or not; `attachTapped` and `cameraTapped` at info; `readOnly` at notice, on or off; never the draft, its length, or what the accessory or the reason say |
| `ui.bubble` | ``Bubble`` | `appeared` at debug, with its side, `leading` or `trailing`, and its place in its run; `retryTapped` and `quoteTapped` at info; `replied` at info, with `source=gesture` or `source=accessibilityAction`; never the message, its sender, its time or its quote |
| `ui.file-card` | ``FileCard`` | `opened` at info; its transfer's control writes as the transfer overlay; never the file's name, type or size |
| `ui.poll-card` | ``PollCard`` | `voted` and `unvoted` at info, with the option's place; `viewVotesTapped` at info; `results` at debug, shown or not; its rows write their own; never the question, an option's words, the votes or who voted |
| `ui.location-card` | ``LocationCard`` | `appeared` and `phaseChanged` at debug, with the phase (place, live, ended, courier); `opened` and `stopTapped` at info; never the place's name or address, the app's words, a time, a distance, or where anyone is |
| `ui.media-viewer` | ``MediaViewer`` | `shown` at notice, with the index and the count, and `dismissed` at notice, with how, `closeButton`, `picture` or `escape`; `chromeToggled` at info, with whether the bars show; `actionTapped` at info, with the action's kind and the index; `page` at debug, with the index it rested on; its pages, photos and caption write their own; never an item's words, its identifier or what it shows |
| `ui.media-mosaic` | ``MediaMosaic`` | `opened` at info, with the tile's position; its tiles write their own; never an item's identifier or what it shows |
| `ui.verification-list` | ``VerificationList`` | `shown` at debug, with how many checks are verified and how many there are, as it appears and as that changes; `verifyTapped` at info, with the kind: the kit's name for its own kinds, `custom` and the redacted identifier for an app's; never the app's words |
| `ui.find-bar` | ``FindBar`` | `matches` at debug, with how many there are in a band, `none`, `one`, `few` or `many`, or `searching` while the app hasn't counted them, as it appears and as the band changes; `previousTapped` at info, and `nextTapped` at info, with `source=button` or `source=return`; its field and buttons write their own; never the words or what they found |
| `ui.match-breakdown` | ``MatchBreakdown`` | `criteriaToggled` at info, with whether the criteria show; never a criterion, a count or the score |
| `ui.answer-card` | ``AnswerCard`` | `likeToggled` at info, with whether the answer is liked now; `commentTapped` at info; its heart, Comment and Read more write their own; never the question or the answer |
| `ui.celebration-overlay` | ``CelebrationOverlay`` | `shown` at notice, with how many faces, as it appears; `dismissed` at notice as it goes; `primaryTapped` at info; `secondaryTapped` at info, with `source=button`, `source=escape` or `source=keyboard`; never its words or whose faces show |
| `ui.completion-list` | `completionList(isPresented:items:edge:onChoose:row:)` | `shown` at debug, with how many rows show, as it appears and as that changes; `chosen` at info, with the row's place and `source=tap` or `source=keyboard`; never the rows' words |
| `ui.media-grid` | ``MediaGrid`` | `section` at debug, with the section's place, as its heading shows; `needsMore` at debug, with how many sections there are, as the last tile shows; `opened` at info and `toggled` at info, with whether the item is ticked now, each with the item's place among all the grid's items; its tiles write their own; never an item's identifier, a heading or what an item shows |
| `ui.photo-slot-grid` | ``PhotoSlotGrid`` | `addTapped` at info, with the kind of the slot, `photo` or `video`; `removed`, `mainSet` and `retryTapped` at info, with the photo's slot; `reordered` at info, with the slots it moved from and to; `privacyChanged` at info, with the slot and whether it's hidden now; `uploadFailed` at warning, with the slot, once as it fails; its upload controls write their own; never a photo, its identifier, its picture or a video's length |
| `ui.scan-overlay` | ``ScanOverlay`` | `appeared` at debug, with the phase it shows, `aiming`, `found`, `notFound` or `unavailable`, and `phaseChanged` at debug, with the phase, each time the phase it shows changes; `chosen` at info, with the place of the thing found among those found; `retryTapped` at info; its buttons write nothing of their own; never what was found, where it is or its name |
| `ui.promotion-list` | ``PromotionList`` | `expanded` at info, with how many offers Show all revealed; `termsOpened`, `applyTapped` and `removed` at info, with the offer's place; `applyFailed` at error, with the offer's place and the error's summary; a code's copy and the section of offers that ended write their own; never an offer's words, code or identifier |
| `ui.slot-picker` | ``SlotPicker`` | `dayChosen` and `slotChosen` at info, each with its place; `fullChosen` at warning, with the full window's place, as a person tries to choose it or as the chosen one fills up; its chip groups write their own taps; never a window's identifier, hours or fee |
| `ui.question-answer-row` | ``QuestionAnswerRow`` | `helpfulToggled` at info, with whether it's on; `allAnswersTapped`, `answerTapped` and `reportTapped` at info; each with the question's identifier redacted; never the question, its answer or who gave it |
| `ui.installment-plan-picker` | ``InstallmentPlanPicker`` | `planChosen` at info, with how many payments the plan takes; `ineligibleShown` at debug, with how many plans show as not to be chosen; its choice group writes its own taps; never an amount, a rate or an identifier |
| `ui.category-tile` | ``CategoryTile`` | `opened` at info, with whether it was available; never its title, its badge or its picture |
| `ui.collection-card` | ``CollectionCard`` | `opened` and `shareTapped` at info; its covers write their own loads; never its name, its count or its covers |
| `ui.address-form` | ``AddressForm`` | `shown` at notice, with how many parts; `validationFailed` at warning, with the part and the reason, as each problem appears; `edited` at debug, with the part, a typed one once the focus leaves it changed; its fields write their own; never the address, the phone number, the calling code, a label or what was typed |
| `ui.review-composer` | ``ReviewComposer`` | `shown` at notice, with how many parts; `validationFailed` at warning, with the part and the reason, as each problem appears; `edited` at debug, with the part, the rating as it changes and the words once the focus leaves them changed; its rating and photos write their own; never the review's words, its title or a photo |
| `ui.provider-card` | ``ProviderCard`` | `actionTapped` at info, with the app's action's place among them, from its button or VoiceOver's action alike; never the provider's name, its facts, or an action's words or identifier. Its face writes its photo's loads |
| `ui.deal-card` | ``DealCard`` | `opened` at info, with the product's identifier redacted; `appeared` and `phaseChanged` at debug, with the phase: `upcoming`, `live`, `almostGone`, `soldOut` or `ended`; never the product's name, its price, the time or the share claimed. Its countdown writes under `ui.countdown`, and its photo its loads |
| `ui.bid-panel` | ``BidPanel`` | `suggestedBidChosen` at info, with the suggestion's place; `placeTapped`, `confirmed`, `cancelled` and `placed` at info; `refused` at warning, with the kind of problem the app gave; `placeFailed` at error, with the error's summary; each placing writes one of `placed`, `refused` and `placeFailed`; `appeared` at debug, with the standing, `none` before a bid, and the reserve where there's one, then `standingChanged` and `reserveChanged`; never an amount, a bid or the app's words. Its action bar, chips and countdown write their own |
| `ui.capture-controls` | ``CaptureControls`` | `shown` and `dismissed` at notice; `closeTapped`, `flipTapped` and `recentOpened`, with the capture's place, at info; `flashChosen` at info, with the mode: `off`, `on` or `automatic`; never a capture or what the camera sees. Its shutter, buttons and captures write their own |
| `ui.story-viewer` | ``StoryViewer`` | `storyShown` at notice, with the story's index among them; `dismissed` at notice, with how a person closed it: `closeButton`, `swipe`, `escape` or `finished`, a tap past the last item; `advanced` and `wentBack` at info, with the source, `gesture` or `accessibilityAction`; `storySwiped` at info, with the way: `next` or `previous`; `item` at debug, with the item's index and the story's count, whoever moved there; `paused` at debug, with whether it's paused; never a name, an identifier or a date. Only a person's moves and closes are written: the app's move on as an item plays out, and its close after the last one, are the app's to write. Its item bars and its face write their own |
| `ui.order-row` | ``OrderRow`` | `opened` at info, with the order's identifier redacted; `actionTapped` at info, with the app's action's place among them and the order's identifier redacted; never the status's words, a line, an amount, a date or an action's words. Its lines write their own, as a line of an order does |
| `ui.bid-history-list` | ``BidHistoryList`` | `shown` at debug, with how many bids it shows as it appears; `changed` at debug, as that count changes; `disappeared` at debug; never an amount, who bid, or when |
| `ui.shelf` | ``Shelf`` | `appeared` and `changed` at debug, with what it shows, `loading`, `cards`, `empty` or `failed`, and how many cards in a band, `none`, `one`, `few` or `many`; `disappeared` at debug; `failedShown` at warning, as its failure line shows; `seeAllTapped` and `retryTapped` at info; `scrolledToEnd` at debug, as a scroll brings its last card into view; its heading writes its own action, and each card its own; never its title, the app's words or an item's identifier |
| `ui.stored-balance-row` | ``StoredBalanceRow`` | `toggled` at info, on or off, as a person turns it; `unavailable` at debug, as it shows a balance that can't be used; its toggle writes its own taps; never an amount, a balance or the app's words |
| `ui.rail-split` | ``RailSplit`` | `chosen` at info, with the place of the item a person chose in the rail or its chip; `paneFailed` at warning, with the chosen item's place, as its failed pane shows; `retryTapped` at info; never an item's words or identifier |
| `ui.listing-row` | ``ListingRow`` | `addTapped` and `providerOpened` at info, with the row's index; its delivery line writes what it shows; never the provider, the price, the delivery or the rating |
| `ui.thumbnail-strip` | ``ThumbnailStrip`` | `thumbnailTapped` at info, with the picture's place among those it shows; `seeAllTapped` at info; `overflowTapped` at info, for a tap on the count of the rest over its last picture, which runs See all; its heading writes its own action, and each picture its loads and retries; never its title, an item's identifier or what a picture shows |
| `ui.list-template` | ``ListTemplate`` | `appeared`, `phaseChanged` and `disappeared`, with the phase: `loading`, `loaded`, `empty`, `failed` or `offline`, never an offline phase's date; `failedShown` at warning; `refreshPulled` at info; `loadMoreRequested` at debug, with the request's number; `pageFailed` at warning, as a request for more throws, with its number and the error's type and case; `retried` at info, as people tap Try Again after it; `reachedEnd` at debug, as the app's end row comes into view; `rowCount` at debug, with how many rows it shows |
| `ui.grid-template` | ``GridTemplate`` | a list template's entries, without `rowCount`; `columns` at debug, with how many columns it lays out; `moduleVisible` at debug, with the module's position from 0, the first time each module comes into view |
| `ui.detail-template` | ``DetailTemplate`` | `appeared`, `phaseChanged`, `disappeared`, `failedShown` and `refreshPulled`, as a list template's; `sectionVisible`, with the section's position from 0, the first time each section comes into view |
| `ui.step-flow-template` | ``StepFlowTemplate`` | `appeared` and `disappeared`; `navigated`, with the steps it moved from and to, numbered from 1; `stepBlocked` at warning, with the step people tried to go on from |
| `ui.info-template` | ``InfoTemplate`` | `appeared`, `phaseChanged`, `disappeared`, `failedShown` and `refreshPulled`, as a list template's; `sectionVisible`, with the section's position from 0, the first time each section comes into view; never the title |
| `ui.settings-template` | ``SettingsTemplate`` | `appeared`, `phaseChanged`, `disappeared` and `failedShown`, as a list template's, with the app's phase, which a search that finds nothing leaves as it is; `rowTapped` at info, with the positions of the row's section and of the row in it, from 0, for a tap on a row's button or link the app left unstyled, never a toggle, a picker or a stepper, nor a kit row that's a button, such as a ``PlaceRow``, ``ThreadRow``, ``CallRow`` or ``NotificationRow``, or a row of a ``ChoiceGroup``, ``OptionSearchList`` or ``PeoplePicker``, which writes its own tap under its own category or its list's; `sectionToggled` at info, with the position of a collapsible section, from 0, and whether it opened, its header writing its own under `ui.disclosure-row`; `searched` at debug, with how many rows a search found, as it starts and each time that changes; never what was typed |
| `ui.form-template` | ``FormTemplate`` | `appeared`, `phaseChanged`, `disappeared` and `failedShown`, as a list template's; `saveTapped`, `saved`, `discardConfirmed` and `discardCancelled` at info; `validationFailed` at warning, with how many fields are in error; `saveFailed` at error, with the error's type and case; never a field's words, what was typed or an error's description |
| `ui.search-template` | ``SearchTemplate`` | `appeared`, `phaseChanged`, `disappeared` and `failedShown`, as a list template's, with the screen's phase: `loaded`, or the results' `offline` or `failed`, which a search's steps leave as it is; `searchPhase` at debug, with the step: `idle`, `typing`, `results` or `noResults`; `scopeChosen` at info, with the scope's position from 0; `resultOpened` at info, with the positions of the result's section and of the result in it, for a tap on a result's button or link the app left unstyled, never a kit row that's a button, such as a ``PlaceRow``, ``ThreadRow``, ``CallRow`` or ``NotificationRow``, or a row of a ``ChoiceGroup``, ``OptionSearchList`` or ``PeoplePicker``, which writes its own tap under its own category or its list's; never what was typed |
| `ui.outcome-template` | ``OutcomeTemplate`` | `appeared` and `disappeared`; `outcome` at notice, with the status: `success`, `failure` or `pending`, as it's first shown and each time it changes; `refreshed` at debug, with the status after each refresh while pending; never the title, the detail or the facts. The app's bar writes its own taps, as an ``ActionBar`` does |
| `ui.sign-in-template` | ``SignInTemplate`` | `appeared` and `disappeared`; `step` at notice, with the step: `identifier` or `code`, as it's first shown and each time it changes; `submitted` at info, with the step; `rejected` at warning, with the step and the reason: `consentMissing`, `invalidIdentifier`, `wrongCode`, `expiredCode`, `tooManyAttempts` or `other`; `failed` at error, with the step and the error's type and case; never the identifier, the code or the app's words |
| `ui.call-template` | ``CallTemplate`` | `appeared` and `disappeared`, as the full call shows and goes, including while it's made small; `callPhase` at notice, with the phase: `incoming`, `outgoing`, `connecting`, `connected`, `reconnecting`, `onHold` or `ended`, as it's first shown and each time it changes; `minimized` and `restored` at notice; never the app's words |
| `ui.conversation-template` | ``ConversationTemplate`` | `appeared`, `phaseChanged`, `disappeared` and `failedShown`, as a list template's; `loadMoreRequested` at debug, as it asks for older items; `keptToNewest` at debug, as people leave the newest item and come back to it; `jumped` at info, by its target (newest, unread or item); never the items or their identity |
| `ui.discovery-template` | ``DiscoveryTemplate`` | `appeared`, `phaseChanged`, `disappeared` and `failedShown`, as a list template's; `stackEmptied` at notice, when the cards it showed run out; never the cards or the filters |
| `ui.onboarding-template` | ``OnboardingTemplate`` | `appeared` and `disappeared`; `page` at debug, with the page's index from 0, as it's first shown and each time it changes; `skipped` at info, with the page people left; `completed` at info; never what a page says. The page indicator writes its own moves, as a ``PageIndicator`` does, and the app's bar its own taps |
| `ui.lock-template` | ``LockTemplate`` | `appeared` and `disappeared`; `locked` at notice, as it shows; `unlockTapped` and `unlocked` at info, with the method: `biometrics` or `passcode`; `failedAttempt` at warning, with the method and how many unlocks with it the app refused while it showed, so a refused face never counts as a wrong passcode; `unlockFailed` at error, with the method and the error's type and case; never a passcode, a digit of one or the app's words |
| `ui.share-code-template` | ``ShareCodeTemplate`` | `appeared` and `disappeared`; `shareTapped`, `scanTapped` and `resetConfirmed` at info; `resetFailed` at error, with the error's type and case; never the code, the link or the app's words. The link's copies are written by the ``CopyableText`` the app gives it |
| `ui.media-send-template` | ``MediaSendTemplate`` | `appeared` and `disappeared`; `optionToggled` at info, with the option's position from 0 and whether it's on; `itemRemoved` at info, with the item's position; `sendTapped` at info, with how many items go; never the media, the caption, who it goes to or the app's words. The send button writes its own taps, as a ``SendButton`` does |
| `ui.place-picker-template` | ``PlacePickerTemplate`` | `appeared` and `disappeared`; `placeChosen` at info, with the list the place is in, `current`, `nearby` or `completions`, and its position in it from 0; `liveLengthChosen` at info, with the length's position from 0; `recentred` at info; `pinMoved` at info, as the app's map comes to rest under the pin; never a place, its coordinates, its distance, what people typed or the app's words. The rows and the search write their own, as a ``PlaceRow`` and a ``SearchField`` do |
| `ui.tabbed-template` | ``TabbedTemplate`` | `appeared` and `disappeared`; `chrome` at debug, with `folded` or `shown`, where the app marks its header to fold; `barShown` at debug, where a marker holds its bar; never a tab's title or what a pane shows. Its tabs write each choice under `ui.tab-strip`, as a ``TabStrip`` does |
| `ui.paged-feed-template` | ``PagedFeedTemplate`` | `appeared` and `disappeared`; `page` at debug, with the page's place from 0, as the feed settles on it; `pinnedOpened` at info, with the item's place, as the app opens its pinned sheet; `muted` at info, with whether the sound is now off; never an item, its words or its actions. Its pause and mute write their own taps, as an ``IconButton`` does, and each page's video whether it may play, under `ui.autoplay` |
| `ui.sheet-template` | ``SheetTemplate`` | `presented` at notice as it shows, with the detent it opens at: `medium`, `large` or `fitted`; `closed` at info as it goes, with how: `closeButton`, `escape` (VoiceOver's), or `elsewhere`, as a swipe down or the app closing it; never the title or the content's words |
| `ui.category-browser-template` | ``CategoryBrowserTemplate`` | `appeared`, `phaseChanged` and `disappeared` at notice, with `loaded`, or `offline` while the app is; its ``RailSplit`` writes each category chosen, by its place, a failed pane and Try Again under `ui.rail-split`; never a category's words or identifier |
| `ui.camera-template` | ``CameraTemplate`` | `appeared` and `disappeared` at notice; `modeShown` at notice as it shows and as its mode changes: `capture`, `live`, `scan` or `tryOn`; `cameraUnavailable` at warning, with the permission, `denied` or `restricted`, never before the app has asked; `results` at debug as they're announced, with how many in bands: `none`, `one`, `few` or `many`; never what the camera sees, what was scanned or found, or the region chosen |
| `ui.live-stream-template` | ``LiveStreamTemplate`` | `appeared` and `disappeared` at notice; `streamShown` at notice as it shows and as the stream's phase changes: `upcoming`, `live` or `ended`; `productOpened` at info, and `reminderToggled` at info with whether it's on, through its proxy; never the stream, the host, a message or a product |
| `ui.page` | the pages' shell, in the kit's own gallery, and a page's own buttons | `appeared` at notice, with the page, its state, the theme's family and the appearance; `stateChanged` and `themeChanged` at debug, as the shell switches them; `disappeared` at notice, with the page; `filtersCleared` at info, with how many filters applied, from the empty product grid's button; `segmentChosen` at info, with the segment's place, as a person chooses one of the requests' segments; never a page's words, and never the accessibility settings the shell forces on |

A template whose top bar has parts marked with `foldsOnScroll()` writes `chrome` at debug, under its own category,
with `folded` or `shown`, once each time those parts fold or come back; one whose content marks a view with
`revealsBarOnceScrolledPast()` writes `barShown` at debug each time the held bar comes in. Neither writes how far
people scrolled or what the parts show.

Views that only draw what they're given write nothing: ``Avatar`` and its presence dot and ring (its edit button is an
``IconButton``, which writes its taps), ``Badge``, ``Chip``, ``TagList``, ``ListRow``, ``FeatureRow``, a call's
``ParticipantTile``, the button styles
(``CardSurfaceButtonStyle`` too), surfaces, text styles, motion and haptics, ``Icon``, ``Separator``, text roles, the
views that format a price, a count, a time or a stock status, the marks (``RatingSymbol``,
``IndicatorDot``, ``SelectionMark``, ``StepMarker``, ``StepConnector``, ``SwipeStamp``) and the placeholders
(``ImagePlaceholder``, ``SkeletonBlock`` and `skeleton(_:)`), and the controls and layouts that only draw
(`legibilityScrim(edge:)`, ``FlowStack``, ``Swatch``, ``CapacityGaugeStyle`` and ``RingGaugeStyle``), the rings
(``RingProgressViewStyle`` and ``SegmentedRing``) and the gesture modifiers
(`edgeSwipeAction(edge:systemImage:label:threshold:perform:)`, `selectableRow(isSelecting:isSelected:)`,
`snapsToCorners(allowed:corner:)` and `holdAction(duration:progress:label:perform:)`), which run the app's action,
telling it the ``ActionSource`` so it can write whether the gesture or the named action asked, or change the binding
it gives. The app, or the view that owns the action, writes the change. None of them writes an amount of money, and
``MatchHighlightText`` never writes the text it highlights.

``AvatarStack`` and ``ReceiptRow`` only show the faces, statuses, names and dates they're given, and write nothing.
``PaymentMethodRow`` writes nothing either: the ``ChoiceGroup`` around it writes the choice, the rows shown
disabled and the content it opens under the chosen method, and never a method's name, its fee, its reason or what
opens under it.

The conversation's shapes, marks and text write nothing either: ``BubbleShape``, ``DeliveryMark``, ``DurationText``,
``WaveformBars``, ``TypingDots``, ``CaptionLabelStyle``, ``DistanceText``, ``CodeGroupsText`` and `watermark(_:)`.
None of them writes a length, a distance, a code or a watermark's text. ``ScaleIndicator`` writes nothing: it shows
where the app's value sits, and the app writes the change that moves it.

``LiveProgressTemplate`` writes nothing of its own: it draws the steps and the arrival its Live Activity's state holds,
the app writes its updates, and its ``StepProgress`` the change of step.

### Levels

| Level | What the kit writes |
|---|---|
| debug | Changes of state: a chip's value, a field's focus, a field valid again, a countdown's phase, content hidden or shown, a QR code drawn, a banner announcing itself |
| info | What people do: a tap, a toggle, closing a banner, asking what a verification badge means |
| notice | What appears, changes what it shows, or goes: a banner, an empty state, a theme installed or changed; a fallback used |
| warning | Problems the view recovers from: a field that's invalid, a string too long for a QR code |
| error | Failures: an action the app gave a view that failed, or a QR code Core Image couldn't draw |

### What entries never carry

Every entry reads `event field=value …`, such as
`appeared tone=warning message=true actions=false closable=true announces=whenPresented`. Its values are the kit's
own words, Booleans and counts. An entry never carries the words, symbols or other text the app gave a view: no
titles, messages, names, labels or what people type. It doesn't carry the accessibility settings the theme follows
either, since they can tell a reader about a person's health.

Read the entries in Console, or keep the most recent in NamusKitCore's `InMemoryLogSink` for a diagnostics screen or
for tests:

```swift
let entries = InMemoryLogSink(capacity: 1_000)
let log = Log(category: "app", sink: entries, minimumLevel: .debug)
```
