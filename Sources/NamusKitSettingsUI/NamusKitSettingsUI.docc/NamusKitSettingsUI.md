# ``NamusKitSettingsUI``

A settings frame any app builds on: kits and the app contribute sections, and the frame keeps them ordered,
searchable and stored.

## Overview

The kit has no views of its own. An app's settings screens are SwiftUI views made of NamusKitUI's components, over one
`@Observable` model:

- A ``Setting`` is one row: a switch, a choice, a number, text, a link, an action or a value to read, with a key, a
  default and the rules its values follow.
- A ``SettingsSection`` groups settings under a title and a footer, in an order.
- A ``SettingsRegistry`` collects every contributor's sections, keeps them in order, and leaves out settings made
  wrongly or under a key that's taken.
- A ``SettingsModel`` keeps the person's values in a `KeyValueStore`, checks and saves each change, searches, shows
  each setting only while its condition holds, resets, exports and imports, runs actions, and streams every change.

### Getting started

Each kit, and the app, contributes its sections:

```swift
let privacy = SettingsSection("privacy", title: "Privacy", order: 200, settings: [
    .toggle("privacy.read-receipts", title: "Read receipts", default: true, keywords: ["seen"]),
    .toggle("privacy.typing", title: "Typing indicator", default: false)
])
let notifications = SettingsSection("notifications", title: "Notifications", order: 300, settings: [
    .toggle("notifications.on", title: "Show notifications", default: true),
    .toggle("notifications.preview", title: "Show previews", default: true, shownWhen: .isOn("notifications.on"))
])
let safety = SettingsSection("safety", title: "Safety", order: 400, settings: [
    .text("safety.contact", title: "Emergency contact", default: "", isPrivate: true)
])
```

The app collects them, through NamusKitCore's `Registry` or directly, and makes the model:

```swift
let registry = SettingsRegistry(sections: [privacy, notifications, safety], log: log)
let settings = SettingsModel(registry: registry, store: UserDefaultsKeyValueStore(), log: log)
```

A screen shows ``SettingsModel/sections`` and changes values with ``SettingsModel/set(_:for:)``:

```swift
List(settings.sections) { section in
    Section {
        ForEach(section.settings) { setting in
            if case .toggle = setting.kind {
                Toggle(isOn: Binding(
                    get: { settings.isOn(setting.key) },
                    set: { try? settings.set(.bool($0), for: setting.key) }
                )) {
                    ListRow(setting.title)
                }
            }
        }
    } header: {
        Text(section.title)
    } footer: {
        if let footer = section.footer { Text(footer) }
    }
}
.searchable(text: $settings.searchText)
```

A kit follows its own settings with ``SettingsModel/updates()``, from any thread. When a value is refused, a screen
shows the error's ``SettingsError/message`` beside the setting.

### What's stored

The store holds only what the person changed away from a setting's default: setting a value back to its default, or
importing it, removes the stored one. So a default the app changes in a later version reaches everyone who never
changed that setting, and an export carries only the person's own changes.

### Private settings

Mark a setting ``Setting/isPrivate`` when its value is the person's private business, such as who their safety
contacts are. It's stored like any other, but ``SettingsModel/exportValues()`` leaves it out,
``SettingsModel/importValues(from:)`` refuses it, and the log writes only its key when it changes.

### Logging

The registry writes under "settings-ui.registry" and the model under "settings-ui": setting keys and section IDs,
which name settings, and counts; a switch's state for settings that aren't private, and an option ID only redacted;
never a number, text, a title, a search or a private value.

## Topics

### Settings

- ``Setting``
- ``SettingKey``
- ``SettingValue``
- ``SettingOption``
- ``SettingCondition``
- ``SettingActionRole``
- ``SettingsSection``

### The frame

- ``SettingsRegistry``
- ``SettingsModel``
- ``SettingChange``
- ``SettingsImportResult``
- ``SettingsError``
