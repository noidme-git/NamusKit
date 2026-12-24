# ``NamusKitModerationUI``

Reporting and moderation on screen: NamusKitModeration's reports and decisions wired to NamusKitUI's views, with no
look and no words of its own.

## Overview

The kit wires two kits together and draws nothing new: NamusKitUI's report form and sheet ask the person why they
report something, and NamusKitModeration's `ReportDesk` files the report and follows its ticket.

- `ReportForm.Reason.init(_:)` makes the form's reason from a reason in the operator's `ReportCatalogue`: its
  identifier, its title as the catalogue gives it, already in the person's language and shown as it is, and whether a
  report for it needs details.

### Words and privacy

Every word a person sees comes from NamusKitUI's form, the operator's catalogue or the app, so the kit ships no
strings.

## Getting started

```swift
import NamusKitModeration
import NamusKitModerationUI
import NamusKitUI

let (first, groups) = catalogue.reasons(for: .item)
let reasons = (first + groups.flatMap(\.reasons)).map(ReportForm.Reason.init)
```
