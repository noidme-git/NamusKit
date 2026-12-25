# ``NamusKitNotifications``

Local notifications, categories and actions, push registration, mutes, and what the person does with notifications,
as typed events.

## Overview

A ``Notifier`` is the one place an app shows notifications from. It asks the person for permission, registers the
app's categories, schedules, replaces and removes notifications by identifier, sets the badge, and turns taps,
actions and text replies into ``NotificationEvent`` values. It works through a ``NotificationScheduler``:
``SystemNotificationScheduler`` is the device's notification center, and ``InMemoryNotificationScheduler`` stands in
for it in tests, where it also acts as the person tapping and replying.

- **Content and triggers.** ``NotificationContent`` says what a notification shows, its thread, who it's about and its
  category; ``NotificationTrigger`` says when: at once, after a delay, at a date, or when the calendar matches.
- **Categories and actions.** A ``NotificationCategory`` lists the ``NotificationAction``s its notifications offer:
  buttons, destructive ones, ones that open the app, and text fields for replies. Actions need the device unlocked
  unless you say otherwise.
- **Events.** ``Notifier/events`` gives what the person does, in order, and tells the system each one was handled
  only when the app's loop moves on, so work done from the lock screen finishes before the app may be suspended. A
  ``NotificationHandler`` takes the events of one category instead, so each part of the app handles its own.
- **Foreground.** A ``PresentationPolicy`` decides how a notification arriving while the app is open is shown, such
  as not at all for the conversation on screen.
- **Mutes.** A ``MuteList`` mutes threads and people, each for a ``MuteLength`` such as 8 hours, 1 week or always,
  and its ``MutePolicy`` says what a mute does: hold a notification back, deliver it quietly, or let it through. A mute
  on someone covers every notification about them, whatever its thread. Critical notifications always get through. The
  notifier and a ``PushContentRewriter`` both follow the policy.
- **Push.** ``PushRegistration`` turns the device token into hex and gives it to your uploader only when it changed,
  and asks your server to forget it when the app's data is wiped.
- **Notification service extensions.** ``PushContentRewriter`` rewrites a push before it's shown and hands the system
  the result exactly once, even when time runs out.
- **A push relay.** ``PushRelayClient`` asks the app's own push relay, such as to wake someone's device: each request
  sealed to a ``PushServerKey`` the app pins and padded to one size, and each answer read only when it was sealed for
  that very request. The relay's address, keys and labels come from the app's ``PushRelayConfiguration``: the kit
  holds none. A ``PushPassBook`` makes the ``PushPass`` each person gets to wake this device, one per
  ``PassAudience``, with the device's tokens sealed to the relay's key. It makes them again before they lapse, when the
  tokens change and when the relay moves to another key, and revokes them for a person the app no longer lets reach it.
  Its one public pass, for people the device doesn't know, carries the alert token alone and is bound to a key, which a
  push through it proves a write to. It asks the relay to deny the passes of the people the app blocks, and in a data
  wipe, to take no pass made before it. A ``PushSender`` wakes someone's device with the pass they gave, as a
  ``PushTemplate`` the relay knows, and sends nothing the pass doesn't allow.

Nothing in the kit is global: make each part once, where the app starts, and pass it on.

## Getting started

### Make a notifier while the app launches

The notifier becomes the system's notification delegate, which it must be before the app finishes launching for a tap
that launched the app to reach it. Make it in your app delegate's `application(_:didFinishLaunchingWithOptions:)` or
your `App`'s initialiser:

```swift
import NamusKitCore
import NamusKitNotifications

let settings = UserDefaultsKeyValueStore(suiteName: "group.com.example.app")!
let files = DiskFileStore(directory: appGroupURL, protection: .completeUntilFirstUserAuthentication)
let mutes = MuteList(store: files)
let notifier = Notifier(scheduler: SystemNotificationScheduler(log: log), mutes: mutes, log: log)
```

Keep the mute list there, in the app group's container and protected until the device's first unlock, and give the
notification service extension a list over the same store, with the same policy. Both can read it whenever a
notification arrives, locked or not. Until the first unlock after the device starts, the mutes can't be read, so
notifications arrive as if nothing were muted.

### Set the categories, then ask for permission

The system keeps one set of categories for the whole app, so collect them all, for example from a `Registry` each
part of the app adds to, and set them at every launch:

```swift
let reply = NotificationAction(id: "reply", title: "Reply", textInput: .init(buttonTitle: "Send"))
let markRead = NotificationAction(id: "mark-read", title: "Mark as Read")
registry.add(NotificationCategory(id: "message", actions: [reply, markRead]))

await notifier.setCategories(registry.entries(of: NotificationCategory.self))

if await notifier.authorization == .notDetermined {
    let authorization = try await notifier.requestAuthorization()
}
```

### Handle what the person does

Start the loop where the app starts. Events wait for it, and the system hears an event was handled when the loop asks
for the next one:

```swift
Task {
    for await event in notifier.events {
        guard case .string(let chat)? = event.notification?.content.userInfo["chat"] else { continue }
        switch event {
        case .opened:
            router.openChat(chat)
        case .action("reply", _, let text?):
            await chats.send(text, toChat: chat)
        case .action("mark-read", _, _):
            await chats.markRead(chat)
        default:
            break
        }
    }
}
```

One loop listens at a time: a new loop, such as a view's task starting again, replaces the one before, and events
that arrive while no loop listens wait for the next. A text reply comes exactly as typed, so trim it if your app
wants to.

To let each part of the app handle its own category, add a handler next to the category instead:

```swift
registry.add(NotificationHandler(category: "message") { event in
    await chats.handle(event)
})
notifier.setHandlers(registry.entries(of: NotificationHandler.self))
```

A push's identifier and user info are whatever its sender wrote: check ``DeliveredNotification/isRemote`` and what it
asks for before acting on it.

### Schedule, replace and remove

```swift
let message = NotificationContent(
    title: "Sam",
    body: "Lunch?",
    threadIdentifier: "chat-7",
    categoryIdentifier: "message",
    userInfo: ["chat": "7"]
)
try await notifier.schedule(message, id: "message-42")

// The same identifier replaces it; removing takes it down, even while it's still on its way.
await notifier.remove(["message-42"])

// When the person opens the conversation:
await notifier.removeDelivered(inThread: "chat-7")
```

### Show nothing for the conversation on screen

```swift
notifier.setPresentationPolicy(PresentationPolicy { notification in
    let onScreen = await MainActor.run { chatScreen.threadIdentifier }
    return notification.content.threadIdentifier == onScreen ? [] : .standard
})
```

### Mute a thread or a person

```swift
try mutes.mute("chat-7", for: .eightHours)
try mutes.mute("chat-9")              // always: until it's unmuted
try mutes.unmute("chat-9")
try mutes.mute(sam, for: .oneWeek)    // every notification about Sam, whatever its thread
```

A notification names who it's about in ``NotificationContent/person``. ``MuteLength/standardChoices`` are the lengths
to offer by default; an app offers its own if it likes.

``Notifier/schedule(_:id:trigger:)`` returns a ``SchedulingOutcome`` that says whether a mute held a notification
back. A mute can't silence what the system delivers in the background: a notification that may arrive after the mute
ends, such as a repeating one, is scheduled as given.

### Keep the server's push token up to date

```swift
let push = PushRegistration(store: settings, log: log) { deviceToken in
    try await api.send(.registerDevice(token: deviceToken))
} unregister: { deviceToken in
    try await api.send(.unregisterDevice(token: deviceToken))
}

func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    Task { try? await push.update(deviceToken: token) }
}
```

### Ask the app's push relay

Pin the relay's keys in the order it moves through them, give the labels its format is bound to, its passes' and
lines' among them, and the app's ID on the relay if the app publishes a public pass:

```swift
let relay = PushRelayClient(
    configuration: PushRelayConfiguration(
        endpoint: URL(string: "https://push.example.com/v1")!,
        serverKeys: [PushServerKey(id: 1, key: inUse), PushServerKey(id: 2, key: next)],
        labels: .init(
            request: Data("example-push/v1/req".utf8),
            answer: Data("example-push/v1/resp".utf8),
            pass: Data("example-push/v1/pass".utf8),
            lines: Data("example-push/v1/set".utf8)
        ),
        appID: "example"
    ),
    route: route,
    store: settings,
    log: log
)

switch await relay.send(["to": .string(pass)], operation: "push", requestID: pushID) {
case .answered(let json):
    handle(json)                   // the relay's own answer: only this ends the tries
case .notSent:
    break                          // nothing left the device
case .noAnswer(let mayHaveArrived):
    retryLater(sameID: mayHaveArrived)
}
```

Keep one request ID for every try of one push, so the relay can tell a try from a new push. The client follows the
relay's clock and its move to the next pinned key itself, and asks once more after each; it never retries otherwise.

### Give people a pass to wake this device

Keep a ``PassAudience`` with each person the app lets reach this device, name the app's ``PushClasses``, and give
the book the device's tokens from both push registrations' uploads:

```swift
extension PushClasses {
    static let call = PushClasses(rawValue: 1 << 0)
    static let message = PushClasses(rawValue: 1 << 4)
}

let passes = PushPassBook(
    client: relay,
    installKeys: KeyRing(secrets: keychain, namespace: "push-install"),
    store: settings,
    log: log
)

send(await passes.tokensChanged(alert: alertToken, voip: voipToken))
let pass = try await passes.pass(for: person.audience, classes: [.call, .message])
await passes.revoke(person.audience)     // once they may no longer: every pass made for them stops working
send(await passes.renewDue())            // when the app opens, and when the relay moves to another key
```

Each call that makes passes again gives them back by audience: send each to its holder. The book's log counts the
passes and lines and says what the relay answered; it never writes a token, an audience, a pass or a key, not even
redacted.

Give the book the whole list of the people the app blocks each time it changes, most recently blocked first. The
relay is asked to deny their passes, and answers a push it drops as it answers one it sends:

```swift
await passes.setBlocked(blocked.map(\.audience))   // the first 64; an empty list lifts every block
```

Publish one public pass for people the device doesn't know, under ``PassAudience/everyone``. It carries the app's ID
and the alert token but no VoIP token, so its holders never ring the device, and it's bound to the key people write
to its person at: the relay takes a push through it only with the ID of a write to that key it saw lately. Renewals
give it back under everyone. Revoking everyone revokes it, and the next public pass is a new one; blocks leave it
out, as the relay can't tell its holders apart:

```swift
let publicPass = try await passes.pass(for: .everyone, classes: .message, boundTo: inboxKey)
```

Each push through the public pass shows the relay the key it's bound to beside the device's alert token, though the
relay keeps neither; a pass made for one person carries no such key. Say so in the app's privacy notice.

### Wake someone with the pass they gave

Name each push the relay knows by its template and the classes it needs. A push the pass doesn't allow never leaves
this device:

```swift
extension PushTemplate {
    static let ring = PushTemplate(name: "ring", classes: .call)
    static let message = PushTemplate(name: "message", classes: .message)
}

let sender = PushSender(client: relay, log: log)

switch await sender.wake(theirPass, as: .ring, hint: sealedCall, requestID: callID) {
case .answered(let json):
    handle(json)                   // "taken", or "gone" for a pass that lapsed
case .notSent:
    break                          // nothing left the device, as for a push the pass doesn't allow
case .noAnswer(let mayHaveArrived):
    retryLater(sameID: mayHaveArrived)
}
```

A push through someone's public pass carries the 32-byte ID of the write it proves, such as the message just sealed
to them; a proof of any other size never leaves this device:

```swift
let outcome = await sender.wake(theirPublicPass, as: .message, proof: messageID)
```

### Erase notifications in a data wipe

```swift
notifier.register(into: &registry)   // first: takes everything off the lock screen, and holds back new ones
mutes.register(into: &registry)
push.register(into: &registry)       // asks the server to forget the token, waiting up to 10 seconds
passes.register(into: &registry)     // no pass made before the wipe counts on the relay, then the lines go
registry.add(installKeys.wipeStep()) // the install key, once the relay no longer needs it
```

The passes' first step runs in the wipe's withdraw phase, before anything is erased, while the network and the install
key still work, and their second erases the tokens, passes and lines the book saved, however the withdrawal ended; the
key ring's runs in the finish phase. Under the wipe's `DataWipe.WithdrawRule.mustSucceed`, a relay that can't be
reached leaves the wipe pending, erasing nothing, until a resume finishes it, and until then the book makes no pass,
in that launch or a later one. Once a wipe has erased the book, that book saves, makes and sends nothing more and its
withdraw step returns at once, but its erase step still removes what is saved under its store key. So an app that goes
on after a wipe in the same process builds its next book and registers it into a new `Registry` and `DataWipe`, or
relaunches: run again, the old wipe would erase what the new book saved, and the key ring's step its key.

### Test without the system

Like the system, the in-memory scheduler waits for the app to handle each response, so start a loop over the events
first, as the app does:

```swift
let scheduler = InMemoryNotificationScheduler(answer: .authorized)
let notifier = Notifier(scheduler: scheduler)
let replies = Task {
    for await event in notifier.events {
        if case .action("reply", _, let text?) = event { return text }
    }
    return nil
}

try await notifier.schedule(message, id: "message-42")
#expect(scheduler.delivered.map(\.id) == ["message-42"])

await scheduler.chooseAction("reply", on: "message-42", text: "On my way")
#expect(await replies.value == "On my way")
```

## Topics

### Showing notifications

- ``Notifier``
- ``NotificationContent``
- ``NotificationSound``
- ``NotificationTrigger``
- ``NotificationRequest``
- ``DeliveredNotification``

### Permission

- ``NotificationAuthorization``

### Categories and actions

- ``NotificationCategory``
- ``NotificationAction``

### What the person does

- ``NotificationEvent``
- ``NotificationEvents``
- ``NotificationHandler``

### The foreground

- ``PresentationPolicy``
- ``ForegroundPresentation``

### Mutes

- ``MuteList``
- ``MuteLength``
- ``MutePolicy``
- ``SchedulingOutcome``

### Push

- ``PushRegistration``
- ``PushContentRewriter``

### Push relay

- ``PushRelayClient``
- ``PushRelayConfiguration``
- ``PushServerKey``
- ``PushPassBook``
- ``PushPass``
- ``PushSender``
- ``PushTemplate``
- ``PushClasses``
- ``PassAudience``
- ``PassPolicy``

### Schedulers

- ``NotificationScheduler``
- ``NotificationSchedulerDelegate``
- ``SystemNotificationScheduler``
- ``InMemoryNotificationScheduler``

### Errors

- ``NotificationError``
