# Pages

See the kit's parts working together: whole screens, each a template filled with the kit's components and wired to
sample data, in every state a person meets it in.

## Overview

A page is the level above the templates. It fills one template with organisms and molecules, keeps what a person
changes in one value, and draws the state it's given from sample data. Pages aren't part of this kit: they live in
the package's NamusKitUIGallery target, which ships no product. It uses the kit as an app does, through its public
API, and reaches only the few internal parts its samples show, such as a deal card's phases, at package access. The
gallery and its tests use the pages to show and to check how the parts fit, and an app builds its own screens the
same way, from its own data, words and actions.

### Where pages sit

The gallery's `Pages` folder holds the shell, the pages and every component's samples, the pages by the template they
fill, as the templates' folders are; its tests are in NamusKitUIGalleryTests:

| Folder | What's in it |
|---|---|
| `Pages/Shell` | The shell a page opens in, the gallery of every page, and the log console |
| `Pages/Lists` | Pages that fill a list, grid or search template: products, the cart, requests, notifications, chats, calls, search, a product's reviews, matches, the products viewed, the shop's search, a category's or a sale's landing, the shop's home, saved lists, people's updates, the shop's deals |
| `Pages/Details` | Pages that fill the detail or info template: a product's page, a profile, a chat's info, an order |
| `Pages/Flows` | Pages that fill a step flow, outcome, sign-in or onboarding: checkout, an order's outcome, signing in, the first run, deleting the account, returning an order's items |
| `Pages/Media` | Pages that fill the discovery or media-send template, or are the media viewer: a deck of profiles, sending picked photos and videos, and a conversation's photos and videos full screen |
| `Pages/Forms` | Pages that fill the form or settings template: editing one's own profile, and the app's settings |
| `Pages/Conversation` | Pages that fill the conversation template through one shared screen: a conversation with one person or a group, with a seller about one product, and with a match |
| `Pages/Calls` | Pages that fill the call template: a voice, video or group call |
| `Pages/Security` | Pages that fill the lock template: the lock over the app |
| `Pages/Sharing` | Pages that fill the share-code template: a person's code to scan, and a group's |
| `Pages/Places` | Pages that fill the place-picker template: a place to send, or where one is, shared live |
| `Pages/Frame` | Pages that fill the tabbed template: a store, with its items, categories and reviews |
| `Pages/Fixtures` | The pages' sample data: a made-up shop, people, chats and calls, with invented names, places and numbers |

`PageSamples.swift` lists the pages, each in its folder, and draws each in its gallery state, so the component
gallery and the website's gallery show it with the kit's other samples.

### How a page is made

Each page has three parts, and a test for each before the code:

- **Its states**, an enumeration that conforms to `PageState`: every moment of the screen worth seeing, such as
  loading, results, a product sold out or a failure, and the one its gallery sample starts in.
- **Its value**, a structure that holds what a person changes on the page, such as the filters chosen, a cart's
  lines or the step checkout is at, and works out what the page shows from it: totals, the phase, which actions are
  open. Every change goes through it, so tests drive a page's rules without drawing it.
- **Its view**, which fills the template from the value and draws nothing of its own: the theme decides every
  colour, font, size and corner, and the components every look and motion. Its words are developer words, passed
  as they are with `Text(verbatim:)`, so the kit's string catalogue gains nothing from a page.

Each page has a preview that opens it in the shell, and one gallery sample in its gallery state.

### The shell

`PageShell` draws a page in a navigation stack with three switchers in a bar under the stack, so every page pushed
onto it keeps them:

- **Look**: the built-in theme family, light or dark, right to left, and the accessibility settings every page must
  answer: Increase Contrast, Reduce Transparency, Reduce Motion, Differentiate Without Color and the largest text.
- **State**: every state the page can be shown in.
- **Log**: the console, in a sheet, with every entry written below the shell from the level chosen up.

The shell forces each accessibility setting through the same path the theme reads the system's settings by, so the
kit's parts on a page draw as they do on a phone with the setting on; the system's own controls follow the phone's
settings, not the shell's. Every switch applies at once, with no transition: the shell adds no motion of its own.
`PageGallery` lists every page by its folder and opens each in the shell.

### Accessibility

Every page is read by VoiceOver as its template's container, in the template's order, and its bar of actions as an
action bar; the conversation's photos and videos full screen, which is the media viewer itself, as the viewer's
container, which VoiceOver's escape closes. The tests draw every state of every page inside a phone's screen, left
to right and right to left, at the default text size and at the largest; its components keep their own labels,
traits and reading order. Nothing on a page is told by colour alone: a sold-out product, a paid placement, a step
done, a payment pending, each says so in words.

### Logging

The shell writes under "ui.page": the page, its state, the theme's family and the appearance as it appears, each state
and look it switches to, and the page going. It never writes a page's words, and never the accessibility settings it
forces on, which can say something about a person's health. Their templates and components write what happens on pages,
under their own categories. A page writes under "ui.page" only what a person does that no component writes for it, as an
app writes its own actions; the "ui.page" row in <doc:Logging> lists each entry. The console is given the log at the
root, outside the theme, as an app gives its log, so it holds every entry a page writes.

### The shop's pages

The first pages are a shop's way from a product to an order: the product grid opens a product's page, and the cart
goes through checkout to the order's outcome. They hold to an honest shop:

- A paid placement is marked as one on its card, and says why it's there.
- A product sold out shows as sold out, never hidden, and can't be added, on its own page too, whatever is chosen.
- A product sold out or coming soon offers Notify Me on its page in place of Add to Cart, which VoiceOver hears as a
  toggle; a live deal counts down to its real end, which never moves, and its price keeps the deal's tone until then.
  The page's own buy button and its bar do the same, and the bar waits until the buy box has scrolled away. The store
  that sells it, the shop's offers, buyers' questions and products from its aisle follow.
- A price shows against its MRP, inclusive of taxes, with the declarations the sample makes about the product; what
  a listing must declare is for the app to know.
- Every fee is a line of the summary from the cart on, and the summary's lines add up to its total; no fee appears
  at the last step.
- Nothing is chosen for a person that costs them: gift wrap starts off, and a coupon is applied only when they
  apply it.
- A way to pay that can't be used for an order, such as paying on delivery over its limit, is turned off with its
  reason.
- Checkout applies one offer at a time, only as a person applies it, and an offer the order is short of says how much
  more it needs. A gift card's balance pays part of the order only once a person turns it on, and says what's left to
  pay another way. What a way to pay asks for opens under it once it's chosen. A payment ID is the order's, so going
  on to the review and back keeps it; a card's security code stays on the step, which the order never keeps, so it's
  asked for each time the step shows.
- A payment is never shown as paid before the shop says so, and nothing on a pending payment asks people to pay
  twice.
- An order's page follows it to the door: each stage, a delivery that failed and when it's tried again, and what
  it cost, every fee a line. It can be cancelled until it ships, which asks first and says where the money goes, and
  returned for a week after delivery, the last day said, through the return's own steps.
- The shop's search holds search by voice and by photo in its field; while the microphone isn't allowed, its button
  is dimmed and says why under the field. As people type, products whose names hold the words show with their photos,
  the matched part in bold and the aisle they're in, and opening one keeps the search among the recent ones.
- The home keeps its search pinned while where things go and its aisles' tabs fold away as people scroll down the
  products, and come back as they scroll up. Its hero of offers moves on by itself, with Pause; signed out, it asks
  people to sign in in place of what it would make for them; and its products go on a page at a time until every
  one has shown. In a quick shop, a card in the cart counts it with a stepper.
- A landing gathers an aisle's products, a category's aisles, or a sale over the whole shop, under its art: a tab
  for each aisle where it has several, All first, its best-rated products on a shelf, and its cards a page at a time.
  A sale counts down to its real start, then to its real end, then says it ended; neither moment ever moves, and only
  its end warns as it nears.
- The deals show each deal's phase from its real start, end and stock: the time to its start, with Notify Me, the
  time to its end, how many are really left, sold out or ended. Deal of the Day holds the biggest discounts, and a
  second shelf what comes next, the soonest first; nothing counts down that can't be had. The page keeps its cards'
  time, so a deal that starts loses its Notify Me and leaves the second shelf.
- A store's page has who the store is on a card that folds away as a tab scrolls, with Follow, which turns to
  Following and counts its followers; its items on shelves of its best sellers and its newest, then every item in
  the template's columns; each aisle it sells in, with how many items, which opens that aisle's; and its reviews,
  their count on their tab, where a rating chosen that no review gave says so, as on a product's page. A store with
  nothing yet says so on each tab.
- Saved lists each show their covers, how many products they hold and whether they're shared. In a list, a product
  whose price dropped since it was saved shows the price it was saved at, with Move to Cart, which moves it out of
  the list into the cart; the others' hearts take them out. A list is shared with friends chosen by name, those who
  see it already dimmed, and nothing written says which list or whom.
- The history lists the products viewed, newest first, each once. Each can be removed from its card's menu, and
  Undo puts it back in its place; Clear All asks first, and turning history off keeps nothing new; nothing written
  says which products were viewed.
- A return asks which items go back and why, then when a courier collects them. An item sold as final sale shows
  why it can't be returned; a change of mind costs a pickup fee, which the reason's menu says before it's chosen and
  the refund shows as a line of its own once an item goes back; nothing is chosen for a person, and Continue before
  a step's choices are made says on the step what's missing, which VoiceOver hears; and once requested, the
  return shows its outcome in the flow's place, so it can't be requested twice. Opened from an order's page, it books
  the order's pickup in the slot chosen, and Back to Order goes back to it.
- A product's reviews open from its page, the most helpful first: each star level shows its share of the ratings and
  each topic how many reviews mention it, a star level chosen stays in the filters bar to remove on its own, filters
  that match nothing say so with a way back, and a review can be reported, giving a reason. Wherever the page asks
  for a review, it offers a way to write one.
- A conversation with a seller keeps the product pinned over it, with its price and whether it's still for sale. It
  suggests questions before the first one, offers below the price once the seller answers, and answers to the
  seller's own price; a product sold out takes no offers. It opens with a note on paying safely, there even before
  the first question.

### The people's pages

The next pages are a matchmaking app's: a deck of profiles to swipe through opens a person's whole profile; the
requests between people, received, sent and accepted, and the notifications open the same profile; and a person
edits their own. They hold to the same honesty, and keep people's privacy:

- A photo or detail a person keeps back is concealed, and never reaches the screen until they let it. On a profile,
  photos, family details and a horoscope are each asked for on their own, and show once an interest between the two
  is accepted, which connects them; contact details aren't asked for. In the requests, each request is answered in
  its own row, and answering one opens nothing else.
- Photos shown to someone carry that viewer's member ID as a watermark.
- Contact details show only once two people are connected, and each view spends one of the month's real
  allowance, which the page shows with when it renews.
- Highlights and boosts show their real allowances; once today's highlights are spent, a swipe up means nothing.
- Swipes are physical, the same in every language, and every swipe is a button and a VoiceOver action too.
- Declining a request, removing a photo and blocking a person each ask first, with a way back where there is one.
- One's own number is shown to no one until one turns that on.
- A new match waits a day for someone to write: its ring empties as the day runs out, the time left says so in words
  and warns in the last hours, and the match leaves the strip, and no longer opens, the moment its day ends, however
  long the page has been open. A conversation opened is read.
- A match's conversation opens on the match: the same ring and time left, and their voice prompt, which plays and
  takes a comment, quoted as one. Icebreakers wait in the field, never sent for the person, and go the moment the
  match expires; once anyone writes, the match no longer expires.
- Deleting the account happens inside the app, as App Review asks: it says what goes and that a subscription isn't
  cancelled with it, asks why without needing an answer, and is held to confirm, or confirmed in a question for
  VoiceOver and keyboards. It's never shown as done before the server says so, and can be closed while it's pending,
  carrying on without the page; a failure says nothing was deleted. Nothing written carries why someone left, not
  even which of the reasons they chose.

### The messenger's pages

The messenger's pages are a chat app's: the inbox opens a conversation, the conversation opens a call and its info,
and the calls list calls back and opens the same info. They hold to how people expect a messenger to behave:

- A conversation opens where the person stopped reading, under a line that counts what's new, and its items show
  whether they're sending, sent, delivered or read, failed with a way to try again, edited or forwarded.
- What's done in a conversation stays: its row shows the last item and any draft, a search finds what was sent, and
  it opens again as the person left it.
- Every content kind the kit draws appears: text and links, photos and albums, a video, a voice message, a file, a
  place, a contact, a poll, and a photo that can be seen once.
- Deleting messages or chats and blocking a person ask first; unblocking doesn't, since it takes nothing away.
- A stranger's conversation warns before anything is shared, and a group only its admins write to says why.
- A call shows only the controls that work in its phase and says when the link is weak. Made small, it's a bar over
  the conversation it was started from, as the person left it, one tap from full and one from ending; that
  conversation starts no second call, and hides Back until the call is closed, so leaving never drops a call.
- A blocked person can't be called from their info, and their info offers Unblock.
- A photo or a video opens the conversation's photos and videos full screen, at the one tapped, in every
  conversation; a photo seen once shows alone, once, and is used up only as it shows. Each is known by the item it
  came in and its place there, so a photo sent twice opens and goes as the one tapped. A protected photo can't be
  saved or sent on, Delete asks first and names what goes, and Reply goes back to the conversation.
- Photos and videos picked to send are looked over first: one photo goes as a photo, or to be seen once; more go as
  an album, any of them removed while another stays. HD asks for full quality, which the app's upload gives. A
  conversation that keeps its media in the app offers no options.
- A place goes from a picker that starts on where the person is, finds places by name, and shares a live location
  only for a length the person chooses, starting at the shortest. The map stays the app's; nothing written carries a
  place, an address or a distance.
- People's updates list the person's own first, then those with something new, then those seen, each face ringed by
  an arc for each update, with how long ago they last posted. One opens full screen at the first update not seen
  yet, and each is seen as it shows; the person's own say how many people viewed each. Nothing moves on by itself,
  and nothing written carries a name or what an update shows.

### The everyday pages

Most apps have the same few screens around their own: settings, signing in, a first run, a search, a lock and a code
to share. The messenger's are the samples, and they hold to how people expect those screens to behave:

- Settings are searched by a setting's name or what it's about, and the notes under the sections step aside while a
  search runs. Media waits for Wi-Fi, and only contacts see when the person was last on, until they choose otherwise.
- Signing in asks for a number and then the code sent to it, each step under a heading of its own. The checkbox
  agrees to the terms alone and starts unticked, and the privacy notice is the note under it, in full a tap away; a
  number or code that's refused says why under its field; a new code is a short wait away; and the number can be
  changed from the code.
- The first run shows what the app does and asks for notifications last. The screen before the system's own
  question offers only the way on to it, never a way past it; the person answers in the system's question, and yes or
  no, the first run goes on.
- The search finds chats by their names and messages by their words, newest first, shows a few of each under All
  with the rest behind See All, and keeps the searches whose results were opened; clearing them asks first. A message
  found opens its chat where the person stopped reading, not at the message.
- The lock offers Face ID first, then a passcode pad that counts wrong passcodes, says how many tries are left and
  waits a minute after five, and takes no digits while an unlock runs. It covers the chats with the theme's opaque
  background, hides the bar above them and lets them take nothing while it shows, and it's read as a modal
  container; once unlocked, the chats show as they were.
- A code to share holds a link of its own, the one drawn, copied and sent, and is called by one name throughout.
  Resetting it asks first, makes a link never used before and says the old one no longer works; a group's link is
  reset only by its admins, and says so.
- None of them writes what was typed: a number, a code, a passcode or a search.

### Adding a page

1. Write its tests: its value's rules, its states' phases and entries, its drawing in both directions and how
   VoiceOver reads it.
2. Add its states, its value and its view in the folder of the template it fills.
3. Add it to `PageSample`, in its folder, with its gallery sample and its shell.
4. Add its duty to the log coverage tests and its reading to the accessibility coverage tests.
