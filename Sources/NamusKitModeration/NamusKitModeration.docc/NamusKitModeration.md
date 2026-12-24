# ``NamusKitModeration``

Reporting and moderation for any app: what a person reports, the report and the ticket it becomes, the desk that files
and follows it, and the operator's decision, with no backend and no screens of its own.

## Overview

A person reports a ``ReportSubject``: a person, an item, a message or a photo or video, by its ``ContentID``, the
identifier the app or its server knows it by, with who made it and where it sits when they're known. The ``Report``
names a reason from the operator's ``ReportCatalogue``, and carries the person's own words, their ``Report/Answers``
and any ``Evidence``, bounded by ``Report/Limits`` so it stays within what an operator takes.

Filing a report makes a ``ReportTicket``. Its ``ReportTicket/Number``, such as R-7K2M-9QXD-4HTA, is worked out from
the report's identifier, so the device shows it before the report is sent and the operator works out the same one; a
person can type it back in any case, with I and L read as 1 and O as 0. The operator's ``ReportTicket/Update``s move
the ticket through its ``ReportTicket/State``s, and its ``ModerationDecision`` says what it did, why, and the
``ModerationDecision/Appeal`` it offers.

The operator's ``ReportCatalogue`` lists its reasons, what each asks of the person, and the ``ResponseClock`` its
reports run on. The operator publishes it as one document, which is untrusted input:
``ReportCatalogue/init(document:languages:requiring:limits:)`` reads it strictly in the person's language, and
``ReportCatalogue/validated(requiring:limits:)`` checks it against its rules, its ``ReportCatalogue/Limits`` and the
reasons the app requires, so the app falls back to a catalogue of its own when it's refused.
``ReportCatalogue/reasons(for:)`` gives the reasons for a kind of subject: the pinned ones first, then the rest and
their groups, in the operator's order.

A ``ReportDesk`` files every report the person makes, through whichever ``ReportService`` the app gives it for its
operator: it keeps the ticket, sends the report through an outbox of its own that NamusKitSync keeps across relaunches,
follows the operator's word on the ticket in the order of its dates, and carries an appeal while the decision's appeal
is open. ``InMemoryReportService`` plays the operator in tests and previews. <doc:FilingAReport> sets it up.

What an operator says about content comes as values too: a ``ContentLabel`` on a subject, a ``ContentWarning`` an app
asks before showing, and a ``DenyList`` that denies a subject by its own identifier, by who made it, or by where it
sits.

A ``TextScreen`` finds what an app screens text for, and where each is in the text: contact details such as numbers,
links and email addresses, listed words, numbers that pass a checksum, and names only an operator may use. Its
detectors and their lists are one JSON document, defined in <doc:TextScreenFormat>, which a server reads too, so a
phone and a relay find the same things. ``TextScreen/contactDetails`` is a neutral default an app adds its own to, and
``TextScreen/Limits`` bound the work one text takes. The screen only finds things: what an app does with a finding is
the app's.

A person's own blocks are the app's one ``BlockList``: the people, words, topics and subjects they block, saved in a
``BlockListStore`` and merged with their other devices' copies, so a restored copy never brings back what they
unblocked. Its ``BlockList/Reader`` answers at once, for code that mustn't hold the list and for an app extension. The
``VisibilityPolicy`` puts it all together, the blocks, the deny list, the operator's labels and the warnings, into one
``ContentVisibility`` for each subject an app may show. <doc:Blocking> wires the one list to the app's screens and its
notification service extension.

This kit is about content and reports. NamusKitSafety is about a person's own safety (SOS, check-ins and reminders),
and the two share no types.

### Words and privacy

Every word a person sees comes from the operator, such as the catalogue's titles and the reasons for a decision, or
from the app. So the kit ships no strings. A report's details and answers are the person's own words, and the
subjects' identifiers are personal data: the kit's values are pure value code and log nothing, and code that logs
writes an identifier only redacted, never a report's words. The desk logs under "moderation.desk", and each send under
"moderation.transport": states, counts, kinds of subject and error cases, never a report's words, an identifier, a
ticket's number or the record digest.

## Topics

### Essentials

- <doc:FilingAReport>
- <doc:ReportRecords>
- <doc:DataFormats>

### The report desk

- ``ReportDesk``
- ``ReportDesk/Limits``
- ``ReportService``
- ``InMemoryReportService``

### Subjects and reports

- ``ReportSubject``
- ``ContentID``
- ``Report``
- ``Evidence``
- ``ModerationError``

### Tickets

- ``ReportTicket``
- ``ReportTicket/Number``
- ``ReportTicket/State``
- ``ReportTicket/Update``

### Decisions

- ``ModerationDecision``
- ``ModerationDecision/Outcome``
- ``ModerationDecision/Appeal``

### Labels and deny lists

- ``ContentLabel``
- ``ContentWarning``
- ``DenyList``

### Blocks and what to show

- <doc:Blocking>
- ``BlockList``
- ``BlockList/Item``
- ``BlockList/Snapshot``
- ``BlockList/Reader``
- ``BlockList/Limits``
- ``BlockListStore``
- ``FileBlockListStore``
- ``InMemoryBlockListStore``
- ``VisibilityPolicy``
- ``ContentVisibility``

### The catalogue

- ``ReportCatalogue``
- ``ReportCatalogue/Reason``
- ``ReportCatalogue/Group``
- ``ReportCatalogue/Contact``
- ``ReportCatalogue/Limits``
- ``ResponseClock``

### Text screens

- <doc:TextScreenFormat>
- ``TextScreen``
- ``TextScreen/contactDetails``
- ``TextScreen/Limits``
- ``TextScreen/Detector``
- ``TextScreen/Entry``
- ``TextScreen/WordMode``
- ``TextScreen/Checksum``
- ``TextScreen/Finding``
- ``TextScreen/DocumentError``
- ``TextScreen/DocumentProblem``
