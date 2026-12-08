# ``NamusKitNotifications``

Local notifications, categories and actions, push registration, mutes, and what the person does with notifications,
as typed events.

## Overview

A ``Notifier`` is the one place an app shows notifications from. It asks the person for permission, registers the
app's categories, schedules, replaces and removes notifications by identifier, sets the badge, and turns taps,
actions and text replies into ``NotificationEvent`` values. It works through a ``NotificationScheduler``:
``SystemNotificationScheduler`` is the device's notification center, and ``InMemoryNotificationScheduler`` stands in
for it in tests, where it also acts as the person tapping and replying.

- **Content and triggers.** ``NotificationContent`` says what a notification shows, its thread and its category;
  ``NotificationTrigger`` says when: at once, after a delay, at a date, or when the calendar matches.
- **Categories and actions.** A ``NotificationCategory`` lists the ``NotificationAction``s its notifications offer:
  buttons, destructive ones, ones that open the app, and text fields for replies. Actions need the device unlocked
  unless you say otherwise.
- **Events.** ``Notifier/events`` gives what the person does, in order, and tells the system each one was handled
  only when the app's loop moves on, so work done from the lock screen finishes before the app may be suspended.
- **Foreground.** A ``PresentationPolicy`` decides how a notification arriving while the app is open is shown, such
  as not at all for the conversation on screen.
- **Mutes.** A ``MuteList`` mutes threads until a date. The notifier schedules nothing in a muted thread and shows
  nothing for one in the foreground; a ``PushContentModifier`` delivers its pushes quietly.
- **Push.** ``PushRegistration`` turns the device token into hex and gives it to your uploader only when it changed.
- **Notification service extensions.** ``PushContentModifier`` changes a push before it's shown and hands the system
  the result exactly once, even when time runs out.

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
let mutes = MuteList(store: settings)
let notifier = Notifier(scheduler: SystemNotificationScheduler(), mutes: mutes, log: log)
```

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
        switch event {
        case .opened(let notification):
            router.openChat(notification.content.userInfo["chat"])
        case .action("reply", let notification, let text?):
            await chats.send(text, toChat: notification.content.userInfo["chat"])
        case .action("mark-read", let notification, _):
            await chats.markRead(notification.content.userInfo["chat"])
        default:
            break
        }
    }
}
```

A push's identifier and user info are whatever its sender wrote: check ``DeliveredNotification/isRemote`` and what it
asks for before acting on it.

### Schedule, replace and remove

```swift
let message = NotificationContent(
    title: "Asha",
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

### Mute a thread

```swift
mutes.mute("chat-7", until: .now.addingTimeInterval(8 * 60 * 60))
mutes.mute("chat-9")              // until it's unmuted
mutes.unmute("chat-9")
```

### Keep the server's push token up to date

```swift
let push = PushRegistration(store: settings, log: log) { deviceToken in
    try await api.send(.registerDevice(token: deviceToken))
}

func application(_ application: UIApplication, didRegisterForRemoteNotificationsWithDeviceToken token: Data) {
    Task { try? await push.update(deviceToken: token) }
}
```

### Erase notifications in a data wipe

```swift
notifier.register(into: &registry)   // first: takes everything off the lock screen
mutes.register(into: &registry)
push.register(into: &registry)
```

### Test without the system

```swift
let scheduler = InMemoryNotificationScheduler(answer: .authorized)
let notifier = Notifier(scheduler: scheduler)

try await notifier.schedule(message, id: "message-42")
#expect(scheduler.delivered.map(\.id) == ["message-42"])

await scheduler.chooseAction("reply", on: "message-42", text: "On my way")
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

### The foreground

- ``PresentationPolicy``
- ``ForegroundPresentation``

### Mutes

- ``MuteList``

### Push

- ``PushRegistration``
- ``PushContentModifier``

### Schedulers

- ``NotificationScheduler``
- ``NotificationSchedulerDelegate``
- ``SystemNotificationScheduler``
- ``InMemoryNotificationScheduler``

### Errors

- ``NotificationError``
