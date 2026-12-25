# ``NamusKitModerationUI``

Reporting and moderation on screen: NamusKitModeration's reports and decisions wired to NamusKitUI's views, with no
look and no words of its own.

## Overview

The kit wires two kits together and draws nothing new: NamusKitUI's report form and sheet ask the person why they
report something, and NamusKitModeration's `ReportDesk` files the report and follows its ticket.

- `ReportForm.Reason.init(_:)` makes the form's reason from a reason in the operator's `ReportCatalogue`: its
  identifier, its title as the catalogue gives it, already in the person's language and shown as it is, and whether a
  report for it needs details.
- ``ReportFiling`` gives the form the catalogue's reasons for a kind of subject, the pinned ones first, and files what
  the person chose and wrote through the desk, as one `Report` on the subject, dated by the app's clock. It hands back
  the desk's `ReportTicket`, waiting to be sent, with its number, for the app to keep or show.
- `contentGate(_:)` shows content inside a view only where NamusKitModeration's `VisibilityPolicy` says to show it as
  it is: content it hides isn't drawn at all, and content behind a warning is concealed as hidden content is, as the
  kit has no look yet for showing it past one. A list or a feed drops what the policy doesn't show from its data
  instead, before its `ForEach`.

### Words and privacy

Every word a person sees comes from NamusKitUI's form, the operator's catalogue or the app, so the kit ships no
strings. ``ReportFiling`` writes under "moderation-ui.filing": a report filed, refused or failed, by the error's case,
never the reason, the details or the subject. The gate writes nothing.

## Getting started

Make one ``ReportFiling`` beside the app's started `ReportDesk`, and load the operator's catalogue once a screen
shows:

```swift
import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI

let filing = ReportFiling(desk: desk, log: log)
let catalogue = await desk.catalogue()
```

Every report goes through NamusKitUI's one report sheet, with the reasons the catalogue lists for the kind of thing
reported, and files through the same call, whatever the person reports from.

### Report a person from their safety menu

A person's `SafetyMenu`, on their profile or in a conversation with them, files a report on `ReportSubject.person(_:)`.
It gives no subject for an identifier past a subject's 128 bytes, so the menu shows only for a person who has one:

```swift
if let subject = ReportSubject.person(profile.personID) {
    SafetyMenu(
        name: profile.name,
        reasons: filing.reasons(catalogue, for: .person),
        reportQuestion: Text("Why are you reporting \(profile.name)?"),
        report: { reasonID, details in
            try await filing.file(subject, reasonID: reasonID, details: details)
        },
        block: { try await blocks.block(.person(profile.personID)) }
    )
}
```

### Report a listing from its menu

Anything that isn't a person has its own menu of more actions, and its Report opens the sheet for the thing itself.
A listing, or any item people post, is `ReportSubject.item(_:owner:)`:

```swift
@State private var reported: ReportSubject?

ListingRow(listing)
    .overlay(alignment: .topTrailing) {
        OverflowMenu(items: [
            MenuAction(id: "report", "Report", systemImage: "flag") {
                reported = .item(listing.address, owner: listing.owner)
            }
        ])
    }
    .reportSheet(
        item: $reported,
        question: Text("Why are you reporting this listing?"),
        reasons: filing.reasons(catalogue, for: .item)
    ) { subject, reasonID, details in
        try await filing.file(subject, reasonID: reasonID, details: details)
    }
```

### Report a message from its menu

A message is `ReportSubject.message(_:in:author:)`, reported from the menu a long press opens on it. The row gives
VoiceOver the same Report, so no one needs the long press:

```swift
@State private var isHeld = false
@State private var reported: ReportSubject?

MessageRow(message)
    .onLongPressGesture { isHeld = true }
    .accessibilityAction(named: Text("Report")) {
        reported = .message(message.id, in: conversation.id, author: message.sender)
    }
    .previewMenu(isPresented: $isHeld, actions: [
        MenuAction(id: "report", "Report", systemImage: "flag") {
            reported = .message(message.id, in: conversation.id, author: message.sender)
        }
    ])
    .reportSheet(
        item: $reported,
        question: Text("Why are you reporting this message?"),
        reasons: filing.reasons(catalogue, for: .message)
    ) { subject, reasonID, details in
        try await filing.file(subject, reasonID: reasonID, details: details)
    }
```

A report the desk refuses, such as one past its limits, throws its `ModerationError`, and the report form says
the report didn't go, as it does for anything the app's report throws.

### Gate what the policy hides

NamusKitModeration's `VisibilityPolicy` decides, for each thing a screen shows, whether to show it, hide it or warn
first, from what the person blocks, what the operator denies, its words, and the labels and warnings it carries.

A list or a feed drops what the policy doesn't show from its data before its `ForEach`, so every row is one view and a
`List` or a lazy stack still builds only the rows on screen. Filter once when the posts, the blocks, the labels or the
deny list change, not in `body`, and keep only `.show`, so content behind a warning is concealed there as the gate
conceals it:

```swift
shownPosts = posts.filter { post in
    policy.visibility(
        of: .item(post.address, owner: post.author),
        text: post.text,
        labels: labels,
        blocks: blocks.snapshot,
        deny: deny
    ) == .show
}
```

```swift
List {
    ForEach(shownPosts) { post in
        PostRow(post)
    }
}
```

Inside one view, such as a post's photo or a message's body, hand the policy's answer to `contentGate(_:)`. What it
hides isn't drawn, and the view around it closes up:

```swift
VStack(alignment: .leading) {
    Text(post.text)
    PostPhoto(photo)
        .contentGate(policy.visibility(
            of: .media(photo.hash, in: post.address, owner: post.author),
            labels: labels,
            blocks: blocks.snapshot,
            deny: deny
        ))
}
```

## Topics

### Filing reports

- ``ReportFiling``
