# ``NamusKitSafety``

Personal safety: an SOS to the people the person chose, scheduled check-ins that tell them when one is missed, and
safety reminders.

## Overview

The kit keeps no contacts and no network. The app chooses who to alert, as ``Recipient``s, and sends each
``SafetyAlert`` its own way through an ``AlertSender``: its messaging, a server that sends texts, or pushes. An alert
says what happened, never words, so the sender writes it in the app's voice and the person's language.

- **SOS.** An ``SOS`` counts down for a few seconds the person can cancel, then alerts everyone with where they are,
  found with NamusKitPlaces' `Locator`. It looks for the location from the start of the countdown, waits a little
  for it, goes without it if it isn't found in time, and sends it as soon as it is. While it's ongoing, newer
  locations follow; when the person stops it, an all-clear follows the SOS and takes the place of the locations that
  haven't gone yet.
- **Check-ins.** A ``CheckInTimer`` asks the person to check in on a plan: once, such as for a walk home, every few
  hours, or at set times. A check-in they miss, once its grace period runs out too, goes to the recipients the same
  way, and their next check-in sends the all-clear. They can snooze one, or stop the check-ins. An
  ``EscalationScheduler`` hands each missed check-in to the app's server ahead of time, so it goes even when the app
  can't send it.
- **Reminders.** ``Reminders`` schedules safety reminders through NamusKitNotifications' `Notifier`, kept apart from
  the app's other notifications. The check-in timer uses it to prompt the person ahead of time, and
  ``CheckInActions`` puts "I'm safe" and "Snooze" buttons on those prompts.

Each alert goes to each recipient one at a time, an incident's alerts in order, and is tried again with a growing wait
until the app's sender accepts it, or, with a limit in its ``SafetyAlert/RetryPolicy``, until the kit gives up and says
so. An alert waiting to be tried again holds back only its own incident's alerts, so a new emergency goes at once, and
alerts about different incidents can arrive out of order: the ``AlertSender`` words each with when it was raised and
sends its incident with it, so a late all-clear never reads as the end of a newer SOS. Every step shows in the
``Incident`` that the SOS's and the timer's states carry, for a screen to show. An ``AlertPolicy`` sets how precise the
location in the alerts is, how often a newer one follows, and how alerts are tried again. Given a store, both keep what
they need for the next launch, so an SOS that's ongoing, an open missed check-in, or an alert still on its way carries
on when the app runs again.

Time runs on the clock the app injects, so tests move it by hand and never sleep. Give each part the app's
NamusKitCore `Log` to see every step: the SOS writes under "safety.sos", the timer under "safety.check-ins", reminders
under "safety.reminders" and the prompts' buttons under "safety.check-in-actions". Recipients, incidents, alerts and
reminders appear only as redacted identifiers, and never a place, a name, a text or the time of a check-in.

## Limits

Everything the kit does, it does while the app runs. While the app is suspended or closed, no check-in falls due, no
missed check-in goes, no alert is tried again and no newer location follows; it all carries on only when the app runs
again. The prompts still show, as the system shows them on its own. Plan for it:

- **A check-in the recipients can rely on needs a server.** A missed check-in happens to exactly the person who can't
  open the app. Give the ``CheckInTimer`` an ``EscalationScheduler`` that hands each missed check-in to the app's
  server, which sends it unless the person checks in first.
- **Hand alerts to a server that keeps them.** Return from the ``AlertSender`` only once a server holds the alert, so
  what the sender has accepted reaches the recipient without the app.
- **Follow the location in the background for an SOS.** Give the SOS's locator a `SystemLocationSource` made with
  `updatesInBackground: true`, and turn on the location background mode, so newer locations follow while the phone is
  locked in a pocket. Without them, they follow only while the app is in front.
- **Let a change reach the server before the app is suspended.** ``CheckInTimer/checkIn()``,
  ``CheckInTimer/snooze(for:)`` and the timer's other changes return at once and reach the prompts and the escalation
  scheduler in the background. ``CheckInActions`` waits for them before its buttons return. An app that checks in
  from elsewhere in the background, such as an App Intent, awaits ``CheckInTimer/waitForHandOff(timeLimit:)`` before
  it says it's done; in the foreground, it asks the system for a little time in the background around the same wait.
- **Keep the store private.** What the SOS and the timer keep holds the people they alert and the person's location:
  give them a `DiskFileStore` with data protection, left out of backups.
- **Make the services after the first unlock, or call reload.** A protected store can't be read before the device's
  first unlock after a restart, and the app may be woken then, by a push or a location event. The SOS and the timer
  then leave what they kept, the prompts and the escalation scheduler as they are, until they can read it: call
  ``SOS/reload()`` and ``CheckInTimer/reload()`` when protected data becomes available. Until then, the timer turns
  down a new plan or a snooze with ``SafetyError/storeUnavailable``, and a data wipe's step fails so the wipe runs it
  again. What a newer version of the kit kept, as after the app went back to an older version, this one never reads:
  the timer turns the same changes down with ``SafetyError/storeFromNewerVersion`` until a version that reads it runs,
  so ask the person to update the app; the SOS leaves it until then or a data wipe. A data wipe forgets the timer's
  copy unread as well, unless the timer has an escalation scheduler, which may hold a missed check-in it names: then
  the wipe's step fails with the same error until that version runs.

## Getting started

Send alerts the app's way:

```swift
import NamusKitSafety

struct MessagingAlertSender: AlertSender {
    let messenger: Messenger

    func send(_ alert: SafetyAlert, to recipient: Recipient) async throws {
        try await messenger.send(SafetyMessage(alert), to: recipient.id)
    }
}
```

Create the SOS once, where the app starts, and start it from a button:

```swift
let safetyFiles = DiskFileStore(
    directory: .applicationSupportDirectory.appending(path: "Safety"),
    protection: .completeUntilFirstUserAuthentication,
    isExcludedFromBackup: true
)
let source = SystemLocationSource(updatesInBackground: true, log: log)
let locator = Locator(source: source, log: log)
let sos = SOS(sender: sender, locator: locator, store: safetyFiles, log: log)

try sos.start(alerting: family.map { Recipient(id: $0.id) })   // counts down 5 seconds
sos.cancel()                                                 // a mistake: nothing goes
sos.stop()                                                   // safe now: the all-clear goes
```

Show its ``SOS/state``: counting down, active with how each recipient's alerts are getting on, ended, or failed with
the reason.

Run check-ins with prompts the person can answer from the notification, and a server that sends a missed check-in
when the app can't:

```swift
let reminders = Reminders(notifier: notifier, log: log)
let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "In 10 minutes", log: log)
let checkIns = CheckInTimer(
    sender: sender,
    locator: locator,
    prompts: actions.prompts(reminders: reminders, due: timeToCheckIn, warning: lastChance),
    escalations: serverEscalations,
    store: safetyFiles,
    log: log
)
actions.register(into: &registry, for: checkIns)

try checkIns.start(
    CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9)), gracePeriod: .seconds(30 * 60)),
    alerting: family
)
checkIns.checkIn()
```

With several timers, give each a path of its own and register the actions once, for all of them:
`actions.register(into: &registry, for: walkHome, daily)`. Each button then goes to the timer whose prompt it's on.

Add the services' steps to the app's data wipe, which stops them without sending an all-clear:

```swift
sos.register(into: &registry)
checkIns.register(into: &registry)
```

## Topics

### SOS

- ``SOS``
- ``Incident``

### Check-ins

- ``CheckInTimer``
- ``CheckInActions``
- ``EscalationScheduler``

### Alerts

- ``SafetyAlert``
- ``Recipient``
- ``AlertSender``
- ``AlertPolicy``
- ``SafetyError``

### Reminders

- ``Reminders``
