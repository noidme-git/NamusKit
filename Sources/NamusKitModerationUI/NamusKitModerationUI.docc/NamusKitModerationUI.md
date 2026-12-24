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
- `contentGate(_:)` shows a view only where NamusKitModeration's `VisibilityPolicy` says to show it as it is: content
  it hides isn't drawn at all, and content behind a warning is concealed as hidden content is, as the kit has no look
  yet for showing it past one.

### Words and privacy

Every word a person sees comes from NamusKitUI's form, the operator's catalogue or the app, so the kit ships no
strings. ``ReportFiling`` writes under "moderation-ui.filing": a report filed, refused or failed, by the error's case,
never the reason, the details or the subject. The gate writes nothing.

## Getting started

```swift
import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI

let filing = ReportFiling(desk: desk, log: log)

// A feed shows each post as the policy decides.
PostRow(post)
    .contentGate(policy.visibility(of: subject, text: post.text, blocks: blocks.snapshot))

// An item's menu reports it: the sheet shows while `reported` isn't nil.
row.reportSheet(
    item: $reported,
    question: Text("Why are you reporting this?"),
    reasons: filing.reasons(catalogue, for: .item)
) { subject, reasonID, details in
    try await filing.file(subject, reasonID: reasonID, details: details)
}
```

## Topics

### Filing reports

- ``ReportFiling``
