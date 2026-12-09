# ``NamusKitOnboardingUI``

The model behind an app's onboarding: its steps and their order, the person's progress, and honest permission asks
connected to the kits whose features need each permission.

## Overview

The kit has no views of its own. Each step is a screen of the app's, made of NamusKitUI's components, over one
`@Observable` model, ``OnboardingModel``, that follows an ``OnboardingPolicy``:

- **Steps.** ``OnboardingStep`` names what each screen is for: a welcome, a profile, a permission, a step of the
  app's own, and the finish.
- **Progress.** The model saves the person's ``OnboardingProgress`` in a Core `KeyValueStore` after every step, so a
  person who leaves halfway comes back where they left, and one who finished never sees the flow again.
- **Permissions, as Apple asks.** A permission step explains first, and its one button shows the system's prompt.
  Every permission step may be skipped, a refusal never blocks the app, a permission already answered is never asked
  again, and after a refusal the step can show the way to Settings. A ``PermissionState`` is a permission as a screen
  shows it: its status, NamusKitUI's `PermissionStatus`, which the sources map from each framework's own type, and
  the one action the screen offers.

Each permission comes from a ``PermissionSource``: ``NotificationPermissionSource`` through NamusKitNotifications'
`Notifier`, ``LocationPermissionSource`` through NamusKitPlaces' `Locator`, and ``SystemContactsPermissionSource``
through Apple's Contacts framework. ``ScriptedPermissionSource`` stands in for any of them in tests and previews.

``Permission/contacts`` is the device's address book, the setting Apple calls Contacts. It isn't NamusKitContacts,
which keeps the people an app knows for itself and needs no permission.

### Getting started

Make the policy, connect the permissions, and decide at launch whether to show onboarding:

```swift
let policy = OnboardingPolicy(
    steps: [.welcome, .profile, .permission(.notifications), .permission(.location), .finish],
    optionalSteps: [.profile]
)
let onboarding = OnboardingModel(
    policy: policy,
    permissions: [
        NotificationPermissionSource(notifier: notifier),
        LocationPermissionSource(locator: locator),
    ],
    store: UserDefaultsKeyValueStore(),
    log: log
)
if !onboarding.isFinished {
    showOnboarding(onboarding)
}
```

Show each step, and ask for a permission from its screen's one button:

```swift
struct PermissionPage: View {
    let onboarding: OnboardingModel
    @Environment(\.openURL) private var openURL

    var body: some View {
        if let state = onboarding.currentPermissionState {
            VStack {
                Text("Turn on notifications to know when something new arrives.")
                switch state.action {
                case .request?:
                    Button("Continue") { Task { await onboarding.requestPermission() } }
                case .openSettings?:
                    Button("Open Settings") {
                        openURL(URL(string: UIApplication.openSettingsURLString)!)
                    }
                case nil:
                    EmptyView()
                }
                if onboarding.canSkip {
                    Button("Not Now", action: onboarding.skip)
                }
            }
        }
    }
}
```

Call ``OnboardingModel/refreshPermissions()`` as the app comes back to the front, so a permission turned on in
Settings moves the flow on. The app opens Settings itself, and logs the visit if it wants to; the refresh logs what
changed.

### Logging

``OnboardingModel`` writes under "onboarding-ui": every step shown, continued from, skipped or gone back to, each
permission asked for and its answer, each status read that changed or came too late, and the progress read and saved.
``SystemContactsPermissionSource`` writes its prompt and answer under "onboarding-ui.contacts";
``NotificationPermissionSource`` and ``LocationPermissionSource`` leave theirs to the `Notifier` and the `Locator`. No
entry holds a name or anything the person typed, and the identifiers of the app's own steps are redacted.

## Topics

### The flow

- ``OnboardingModel``
- ``OnboardingPolicy``
- ``OnboardingStep``
- ``OnboardingProgress``
- ``OnboardingError``

### Permissions

- ``Permission``
- ``PermissionState``
- ``PermissionSource``
- ``NotificationPermissionSource``
- ``LocationPermissionSource``
- ``SystemContactsPermissionSource``
- ``ScriptedPermissionSource``
