# Filing a report

Set up one report desk when the app starts, file every report through it, and show the person where each report is.

## Overview

A ``ReportDesk`` is where a person's reports live on the device. It takes three things from the app: the operator's
``ReportService``, a source of the operator's ``ReportCatalogue``, and a `FileStore` to keep its files in. It files
each report as a ``ReportTicket`` with its number at once, sends the report through an outbox of its own, follows the
operator's word on the ticket, and carries the person's appeal. Listings, chats and profiles all file through the one
desk, whatever a person reports from.

### Make the desk

```swift
let desk = ReportDesk(
    service: OperatorService(client: client),
    catalogueSource: { await catalogues.latest() },
    store: DiskFileStore(
        directory: .applicationSupportDirectory.appending(path: "Reports"),
        protection: .completeUntilFirstUserAuthentication,
        isExcludedFromBackup: true
    ),
    log: log
)
var registry = Registry()
desk.register(into: &registry)
try await desk.start()
```

- **The service** is the app's adapter to its operator, over whatever the operator speaks: a relay network, an HTTP
  API or anything else. It meets ``ReportService``'s three calls, files a report idempotently by its identifier, and
  maps the operator's answers onto ``ModerationError``. For tests and previews, ``InMemoryReportService`` plays the
  operator.
- **The catalogue source** gives the operator's catalogue when the desk first needs it, and again on
  ``ReportDesk/catalogue(refresh:)``. Make it keep the last good copy and fall back to the app's own: check what the
  operator publishes with ``ReportCatalogue/init(document:languages:requiring:limits:)`` and
  ``ReportCatalogue/validated(requiring:limits:)`` before it's used.
- **The store** holds the person's data: their reports on their way and their tickets. Protect its files at least
  until the device's first unlock, and keep them out of backups. The desk keeps them under its directory, "reports"
  unless the app names another; <doc:DataFormats> gives the files.
- **Starting** reads the tickets and starts the outbox. Call ``ReportDesk/start()`` once the app can read its files;
  before the first unlock it throws ``ModerationError/storeFailed``, and the app calls it again later. Until then the
  desk files nothing, and keeps the operator's updates it's given for when it starts.
- **A data wipe** takes the desk's step from ``ReportDesk/register(into:)``, which removes every ticket and every
  report on its way.

### File a report

Build the ``Report`` from what the person chose: a new identifier, the ``ReportSubject``, a reason from
``ReportCatalogue/reasons(for:)`` for the subject's kind, their details, answers and evidence, and the date from the
app's clock. Then file it:

```swift
let report = Report(subject: .message(messageID, in: conversationID, author: sender), reasonID: reason.id,
                    details: details, creationDate: now())
let ticket = try await desk.file(report)   // waiting, with its number: show it now
```

The desk checks the report before it keeps anything:

| It throws | When |
|---|---|
| ``ModerationError/unknownReason`` | the catalogue doesn't list the reason for the subject's kind |
| ``ModerationError/invalidReport`` | the report is past ``ReportDesk/Limits/report``, or has no details, blank ones counted as none, for a reason that ``ReportCatalogue/Reason/requiresDetails`` |
| ``ModerationError/listFull`` | the person has ``ReportDesk/Limits/maximumOpenTickets`` open already, 200 by default |
| ``ModerationError/rateLimited(retryAfter:)`` | the person filed ``ReportDesk/Limits/maximumReportsPerHour`` in the last hour, 20 by default; the wait is until the oldest of them is an hour old |
| ``ModerationError/storeFailed`` | the desk hasn't started, or a data wipe is under way |

A report on the same subject for the same reason within ``ReportDesk/Limits/sameReportWindow``, a day by default,
gets the ticket filed before rather than a new one, unless that one failed.

### How a report travels

The desk keeps the ticket first, then adds the report to its outbox, NamusKitSync's `Outbox`, which keeps it across
relaunches. The outbox's transport hands the report to the service, and the operator's answer decides what happens:

- **Taken.** The ticket is sent, and the report leaves the outbox: the operator stores what it takes, so it's never
  sent again.
- **Refused, or a copy of a report the operator holds.** The ticket fails. Filing again makes a new report, with a
  new identifier and number.
- **Asked to wait.** A rate limit waits as long as the operator asks, and an outage is tried again after a backoff,
  for up to the outbox's week; a report still unsent then fails.

When the app knows the operator may be reachable again, as when the network returns, it calls
``ReportDesk/retry()``: the reports waiting out an outage's backoff go at once, and one the operator asked to wait
still waits as long as it asked.

### The operator's word

What the operator says of a ticket later, such as its acknowledgement, a due date and its decision, comes to the app
however its operator sends it, through the same adapter or another, and the app hands each ``ReportTicket/Update`` to
``ReportDesk/receive(_:)``. The desk applies the updates in the order of their dates, as
``ReportTicket/State/canMove(to:)`` allows, so one that comes before its turn waits for it. A copy changes nothing, and
an update for a ticket the desk doesn't hold is ignored. The digest an update gives is matched against the report as
filed: ``ReportDesk/recordMatches(_:)`` says whether the operator recorded what the person sent.

### Appeals

While a decision's ``ModerationDecision/Appeal`` is open, ``ReportDesk/appeal(_:statement:)`` sends the person's
statement through the service and moves the ticket to ``ReportTicket/State/appealed``. One after the deadline, of a
ticket not decided, or while another appeal of the ticket is on its way, is refused before anything is sent.

### What a person sees

``ReportDesk/tickets()`` gives every ticket, the latest filed first, and ``ReportDesk/updates()`` each change from now
on, so a screen follows the person's reports as they move:

| State | What it means for the person |
|---|---|
| ``ReportTicket/State/waiting`` | Filed on the device, with its number; it goes to the operator as soon as it can. |
| ``ReportTicket/State/sent`` | The operator's server has it. |
| ``ReportTicket/State/acknowledged`` | The operator has said it has the report, with the date it promises a decision by when it gives one. |
| ``ReportTicket/State/decided`` | The operator decided: its outcome, its reasons in its own words, and the appeal it offers, with its deadline. |
| ``ReportTicket/State/appealed`` | The person appealed, and the operator is looking again. |
| ``ReportTicket/State/closed`` | Done with: nothing more will happen. |
| ``ReportTicket/State/failed`` | The operator refused it, or holds it already, or it couldn't be sent; filing again makes a new report. |

The kit ships no words: the catalogue's titles and a decision's reasons are the operator's, in the person's language,
and the rest are the app's. A ticket closed or failed is kept ``ReportDesk/Limits/keepClosedTickets`` after it ended,
90 days by default, then goes.

### Tests and previews

``InMemoryReportService`` answers as an operator would, and keeps its own copy of each ticket. Script its answers with
``InMemoryReportService/setError(_:for:)`` (a refusal, a copy, a rate limit, an outage), hold a kind of call with
``InMemoryReportService/hold(_:)`` to see what happens while a report or an appeal is on its way, and move its tickets
with ``InMemoryReportService/move(_:to:dueDate:decision:)``, handing its ``InMemoryReportService/updates()`` to the
desk as the app hands it the operator's:

```swift
let service = InMemoryReportService(catalogue: catalogue, now: { clock.date })
let desk = ReportDesk(service: service, catalogueSource: { catalogue }, store: InMemoryFileStore(),
                      clock: clock, now: { clock.date })
let updates = await service.updates()
Task { for await update in updates { await desk.receive(update) } }

try await desk.start()
let ticket = try await desk.file(report)
try await service.move(ticket.number, to: .acknowledged, dueDate: tomorrow)
```
