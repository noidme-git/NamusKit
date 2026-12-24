# Data formats

The file a ``ReportDesk`` keeps its tickets in, and the payload its outbox carries each report in, so another
implementation can read them.

## Overview

The desk keeps everything under one directory of the `FileStore` the app gives it, "reports" unless the app names
another. What it keeps is the person's data: the reports on their way, with their words, answers and evidence, and the
tickets, with what they reported and why. Give it a store whose files are protected at least until the device's first
unlock and kept out of backups. A data wipe (``ReportDesk/register(into:)``) removes both.

| Path | Holds | Written |
|---|---|---|
| `tickets` | every ticket the desk keeps, with what it knows of the operator's word on it | when a report is filed, when a ticket moves or an update waits for its turn, and when tickets are forgotten; removed by a data wipe |
| `outbox/…` | the files of NamusKitSync's `Outbox`, which holds the reports on their way | by the outbox; emptied by a data wipe |

### The envelope

The tickets file and each report's payload start with their format version as an unsigned LEB128 varint, 1 today,
then hold JSON to the end.

- A tickets file in a version newer than the kit reads is left as it is: the desk starts with no tickets, and writes
  nothing over the file in that run, so the tickets it files then aren't kept for the next launch. A notice in the log
  says so. A data wipe removes it all the same.
- A tickets file in version 1 that can't be read, or in a version the kit never wrote, is removed as the desk starts,
  with a warning, and the desk starts with no tickets.
- A payload the transport can't read, or in a newer version, is refused: its report fails.

The JSON is Foundation's `JSONEncoder` with its default settings: keys are the properties' names, an identifier and a
ticket's number are their text, a state is its name, binary data is base64, a link its text, and a date a number of
seconds since 1 January 2001 at 00:00 UTC. An optional value that's absent is left out.

### The tickets file

An object with one key, `tickets`: an array with one object for each ticket, the earliest filed first, and among
tickets filed at once, by their reports' identifiers. Each has these keys:

| Key | Holds |
|---|---|
| `ticket` | the ``ReportTicket``: `id`, the report's identifier; `subject`, with its `kind`, `subjectID`, and `owner`, `context` and a photo's or video's `url` when known; `reasonID`; `state`; `filedDate`; and, once the operator gives them, `acknowledgedDate`, `dueDate`, `decision` and `recordDigest` |
| `recordMatch` | whether the digest the operator gave last matched the ticket's `recordDigest`; absent until an update gave one |
| `operatorDate` | the date of the operator's latest update applied to the ticket, which later ones are ordered against; absent until one is |
| `appliedUpdates` | the operator's latest updates applied, up to 8, so a copy that comes again changes nothing |
| `heldUpdates` | the operator's updates that came before their turn, up to 8, the earliest first |
| `endDate` | when the ticket closed or failed, by the device's clock, which ``ReportDesk/Limits/keepClosedTickets`` counts from; absent while it's open |

An update has the keys of ``ReportTicket/Update``: `number`, `state`, `date`, and when the operator gives them,
`dueDate`, `decision` and `recordDigest`. A decision has the keys of ``ModerationDecision``: `outcome`, `reasons`
(each with `id`, `title` and, when given, `details`), `decisionDate`, `isAutomated`, and when given, `appeal` (its
`state`, and when given, `deadlineDate` and `outsideRoute`) and `caseNumber`.

A ticket's number isn't kept: it's worked out from the report's identifier, as <doc:ReportRecords> gives.

### A report on its way

The desk adds each report to its outbox as one item: its identifier is the report's identifier's text, its
destination "report:" and that text, and its payload the envelope, version 1, around the JSON of the ``Report``: `id`,
`subject`, `reasonID`, `details`, `answers` (with `isOnBehalf` and `contact` when given, and `links`), `evidence`,
`creationDate`, and `isAnonymous`, true, when the report is filed anonymously; a payload without it isn't anonymous.
Each piece of evidence is an object with one key, its kind, whose value holds what it carries:
`message`, with the message's `id` and its `proof`; `media`, with the photo's or video's `id`; or `link`, with its
`url`.

The item leaves the outbox once the operator takes the report, or the report fails. At a start, the desk brings the
two files in line, for an app that ended between them: a ticket still waiting whose report the outbox took is sent,
one whose report the outbox no longer holds fails, and a report the outbox still holds whose ticket moved on leaves
it.
