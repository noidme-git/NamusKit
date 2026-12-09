# ``NamusKitSafety``

Personal safety: an SOS to the people the person chose, scheduled check-ins that tell them when one is missed, and
safety reminders.

## Overview

The kit keeps no contacts and no network. The app chooses who to alert, as ``Recipient``s, and sends each
``SafetyAlert`` its own way through an ``AlertSender``: its messaging, a server that sends texts, or pushes. An alert
says what happened, never words, so the sender writes it in the app's voice and the person's language.

- **SOS.** An ``SOS`` counts down for a few seconds the person can cancel, then alerts everyone with where they are,
  found with NamusKitPlaces' `Locator`. It looks for the location from the start of the countdown, waits a little
  for it, goes without it if it isn't found in time, and sends it as soon as it is. While it's on, newer locations
  follow; when the person stops it, an all-clear takes the place of whatever hasn't gone yet.
- **Check-ins.** A ``CheckInTimer`` asks the person to check in on a plan: once, such as for a walk home, every few
  hours, or at set times. A check-in they miss, once its grace period runs out too, goes to the recipients the same
  way, and their next check-in sends the all-clear. They can snooze one, or stop the check-ins.
- **Reminders.** A ``ReminderSchedule`` schedules safety reminders through NamusKitNotifications' `Notifier`, kept
  apart from the app's other notifications. The check-in timer uses one to prompt the person ahead of time, and
  ``CheckInActions`` puts "I'm safe" and "Snooze" buttons on those prompts.

Nothing fails silently. Each alert goes to each recipient one at a time, in order, and is tried again with a growing
wait until it goes, or, with a limit in its ``SafetyAlert/RetryPolicy``, until the kit gives up and says so. Every
step shows in the ``Incident`` that the SOS's and the timer's states carry, for a screen to show. Given a store, both
keep what they need for the next launch, so an SOS that's on, an open missed check-in, or an alert still on its way
carries on after the app is closed, and a check-in missed meanwhile is caught up at once.

Time runs on the clock the app injects, so tests move it by hand and never sleep. Give each part the app's
NamusKitCore `Log` to see every step: the SOS writes under "safety.sos", the timer under "safety.check-ins", reminders
under "safety.reminders" and the prompts' buttons under "safety.check-in-actions". Recipients, incidents, alerts and
reminders appear only as redacted identifiers, and never a place, a name or a text.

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
let locator = Locator(source: SystemLocationSource(log: log), log: log)
let sos = SOS(sender: sender, locator: locator, store: settings, log: log)

try sos.start(alerting: family.map { Recipient(id: $0.id) })   // counts down 5 seconds
sos.cancel()                                                 // a mistake: nothing goes
sos.stop()                                                   // safe now: the all-clear goes
```

Show its ``SOS/state``: counting down, active with how each recipient's alerts are getting on, ended, or failed with
the reason.

Run check-ins with prompts the person can answer from the notification:

```swift
let reminders = ReminderSchedule(notifier: notifier, log: log)
let actions = CheckInActions(checkInTitle: "I'm safe", snoozeTitle: "In 10 minutes", log: log)
let checkIns = CheckInTimer(
    sender: sender,
    locator: locator,
    prompts: actions.prompts(reminders: reminders, due: timeToCheckIn, warning: lastChance),
    store: settings,
    log: log
)
actions.register(into: &registry, for: checkIns)

try checkIns.start(
    CheckInTimer.Plan(schedule: .calendar(matching: DateComponents(hour: 9)), gracePeriod: .seconds(30 * 60)),
    alerting: family
)
checkIns.checkIn()
```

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

### Alerts

- ``SafetyAlert``
- ``Recipient``
- ``AlertSender``
- ``SafetyError``

### Reminders

- ``ReminderSchedule``
