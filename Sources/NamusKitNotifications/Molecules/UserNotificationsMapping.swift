import Foundation
import NamusKitCore
import NamusKitWire
import UserNotifications

// Turns this kit's values into the UserNotifications framework's objects and back. Every function here is pure, so
// tests cover the mapping without the system's notification center, which only an app may use.

// MARK: Authorization

extension UNAuthorizationOptions {
    init(_ options: NotificationAuthorization.Options) {
        self = []
        if options.contains(.alert) { insert(.alert) }
        if options.contains(.sound) { insert(.sound) }
        if options.contains(.badge) { insert(.badge) }
        if options.contains(.provisional) { insert(.provisional) }
        if options.contains(.criticalAlert) { insert(.criticalAlert) }
        if options.contains(.providesAppSettings) { insert(.providesAppNotificationSettings) }
    }
}

extension NotificationAuthorization {
    init(_ status: UNAuthorizationStatus) {
        switch status {
        case .notDetermined:
            self = .notDetermined
        case .denied:
            self = .denied
        case .authorized:
            self = .authorized
        case .provisional:
            self = .provisional
        #if os(iOS)
        case .ephemeral:
            // An App Clip's permission for a limited time: it delivers as an app's does.
            self = .authorized
        #endif
        @unknown default:
            // A status this kit doesn't know yet: tell the app no more than that it can't count on delivery.
            self = .denied
        }
    }
}

// MARK: Categories and actions

extension UNNotificationCategory {
    static func make(_ category: NotificationCategory) -> UNNotificationCategory {
        UNNotificationCategory(
            identifier: category.id,
            actions: category.actions.uniquedByID().map(UNNotificationAction.make),
            intentIdentifiers: [],
            hiddenPreviewsBodyPlaceholder: category.hiddenPreviewsBodyPlaceholder,
            categorySummaryFormat: nil,
            options: category.reportsDismissal ? [.customDismissAction] : []
        )
    }
}

extension UNNotificationAction {
    static func make(_ action: NotificationAction) -> UNNotificationAction {
        var options: UNNotificationActionOptions = []
        if action.requiresUnlock { options.insert(.authenticationRequired) }
        if action.isDestructive { options.insert(.destructive) }
        if action.opensApp { options.insert(.foreground) }
        let icon = action.systemImage.map { UNNotificationActionIcon(systemImageName: $0) }
        guard let input = action.textInput else {
            return UNNotificationAction(identifier: action.id, title: action.title, options: options, icon: icon)
        }
        return UNTextInputNotificationAction(
            identifier: action.id,
            title: action.title,
            options: options,
            icon: icon,
            textInputButtonTitle: input.buttonTitle,
            textInputPlaceholder: input.placeholder
        )
    }
}

// MARK: Content

extension UNMutableNotificationContent {
    /// Content showing `content`.
    static func make(_ content: NotificationContent) -> UNMutableNotificationContent {
        let made = UNMutableNotificationContent()
        made.apply(content)
        return made
    }

    /// Sets what `new` says. With `old`, the content as it was read, only what differs from `old` is set, so what this
    /// kit can't read back, such as a push's own sound or its nested user info, stays as it was.
    func apply(_ new: NotificationContent, changedFrom old: NotificationContent? = nil) {
        func changed<Value: Equatable>(_ field: KeyPath<NotificationContent, Value>) -> Bool {
            guard let old else { return true }
            return old[keyPath: field] != new[keyPath: field]
        }
        if changed(\.title) { title = new.title }
        if changed(\.subtitle) { subtitle = new.subtitle }
        if changed(\.body) { body = new.body }
        if changed(\.sound) { sound = new.sound.map(UNNotificationSound.make) }
        if changed(\.badge) { badge = new.badge.map { NSNumber(value: max(0, $0)) } }
        if changed(\.threadIdentifier) { threadIdentifier = new.threadIdentifier ?? "" }
        if changed(\.categoryIdentifier) { categoryIdentifier = new.categoryIdentifier ?? "" }
        if changed(\.interruptionLevel) { interruptionLevel = UNNotificationInterruptionLevel(new.interruptionLevel) }
        if changed(\.relevanceScore) { relevanceScore = NotificationContent.clampedRelevance(new.relevanceScore) }
        if changed(\.userInfo) {
            userInfo = NotificationContent.userInfo(userInfo, changedFrom: old?.userInfo ?? [:], to: new.userInfo)
        }
    }
}

extension NotificationContent {
    /// The content `content` shows, as far as this kit can read it.
    init(_ content: UNNotificationContent) {
        self.init(
            title: content.title,
            subtitle: content.subtitle,
            body: content.body,
            sound: content.sound == nil ? nil : .default,
            badge: content.badge?.intValue,
            threadIdentifier: content.threadIdentifier.isEmpty ? nil : content.threadIdentifier,
            categoryIdentifier: content.categoryIdentifier.isEmpty ? nil : content.categoryIdentifier,
            userInfo: Self.values(of: content.userInfo),
            interruptionLevel: InterruptionLevel(content.interruptionLevel),
            relevanceScore: content.relevanceScore
        )
    }

    /// The content as the system reads it back once it has it: a sound as the default sound, the user info without
    /// the push's `aps` dictionary and without nulls, and the badge and relevance score as the system clamps them.
    var readBack: NotificationContent {
        var content = self
        content.sound = sound == nil ? nil : .default
        content.badge = badge.map { max(0, $0) }
        content.threadIdentifier = threadIdentifier?.isEmpty == true ? nil : threadIdentifier
        content.categoryIdentifier = categoryIdentifier?.isEmpty == true ? nil : categoryIdentifier
        content.userInfo = userInfo.filter { $0.key != Self.systemPayloadKey }.compactMapValues(\.withoutNulls)
        content.relevanceScore = Self.clampedRelevance(relevanceScore)
        return content
    }

    /// A relevance score the system accepts: from 0 to 1, and 0 for one that isn't a number.
    static func clampedRelevance(_ score: Double) -> Double {
        score.isNaN ? 0 : min(max(score, 0), 1)
    }

    /// The key of a push's own dictionary, which belongs to the system.
    static let systemPayloadKey = "aps"

    /// The values of `userInfo` under keys that are text, as JSON, except the push's own `aps` dictionary. Values
    /// that aren't JSON, such as dates or data, are left out, as are those inside arrays and objects.
    static func values(of userInfo: [AnyHashable: Any]) -> [String: JSONValue] {
        var values: [String: JSONValue] = [:]
        for (key, value) in userInfo {
            guard let key = key.base as? String, key != systemPayloadKey else { continue }
            values[key] = JSONValue(propertyList: value)
        }
        return values
    }

    /// `current` with the values changed from `old` to `new`: keys only `old` has are removed, keys whose value
    /// changed or that only `new` has are set, and everything else, the push's `aps` dictionary included, stays.
    static func userInfo(
        _ current: [AnyHashable: Any],
        changedFrom old: [String: JSONValue],
        to new: [String: JSONValue]
    ) -> [AnyHashable: Any] {
        var result = current
        for key in old.keys where new[key] == nil {
            result[key] = nil
        }
        for (key, value) in new where old[key] != value {
            result[key] = value.propertyList
        }
        return result
    }
}

extension JSONValue {
    /// The JSON value a property-list value stands for, or nil for one JSON has no form of, such as a date or data.
    init?(propertyList value: Any) {
        switch value {
        case let text as String:
            self = .string(text)
        case let number as NSNumber:
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                self = .bool(number.boolValue)
            } else if number.doubleValue.isFinite {
                self = .number(number.doubleValue)
            } else {
                return nil
            }
        case let array as [Any]:
            self = .array(array.compactMap(JSONValue.init(propertyList:)))
        case let object as [String: Any]:
            self = .object(object.compactMapValues(JSONValue.init(propertyList:)))
        case is NSNull:
            self = .null
        default:
            return nil
        }
    }

    /// The value as a property list, which the system keeps a notification's user info as; nil for `null`, which a
    /// property list has no form of, so it's left out.
    var propertyList: Any? {
        switch self {
        case .null:
            nil
        case .bool(let value):
            value
        case .number(let value):
            value
        case .string(let value):
            value
        case .array(let values):
            values.compactMap(\.propertyList)
        case .object(let values):
            values.compactMapValues(\.propertyList)
        }
    }

    /// The value as the system keeps it and reads it back: without the nulls a property list can't hold.
    var withoutNulls: JSONValue? {
        switch self {
        case .null:
            nil
        case .bool, .number, .string:
            self
        case .array(let values):
            .array(values.compactMap(\.withoutNulls))
        case .object(let values):
            .object(values.compactMapValues(\.withoutNulls))
        }
    }
}

extension UNNotificationSound {
    static func make(_ sound: NotificationSound) -> UNNotificationSound {
        switch sound {
        case .default:
            .default
        case .named(let name):
            UNNotificationSound(named: UNNotificationSoundName(rawValue: name))
        case .critical(let volume):
            .defaultCriticalSound(withAudioVolume: volume.isNaN ? 1 : min(max(volume, 0), 1))
        }
    }
}

extension UNNotificationInterruptionLevel {
    init(_ level: NotificationContent.InterruptionLevel) {
        switch level {
        case .passive: self = .passive
        case .active: self = .active
        case .timeSensitive: self = .timeSensitive
        case .critical: self = .critical
        }
    }
}

extension NotificationContent.InterruptionLevel {
    init(_ level: UNNotificationInterruptionLevel) {
        switch level {
        case .passive: self = .passive
        case .active: self = .active
        case .timeSensitive: self = .timeSensitive
        case .critical: self = .critical
        @unknown default: self = .active
        }
    }
}

// MARK: Triggers and requests

extension NotificationTrigger {
    /// The trigger as the system reads it back, scheduled at `now`: an interval that doesn't repeat as the date it
    /// delivers at.
    func readBack(scheduledAt now: Date) -> NotificationTrigger {
        guard case .after(let interval, false) = self else { return self }
        return .date(now.addingTimeInterval(max(interval.timeInterval, 0)))
    }
}

extension NotificationTrigger {
    /// The system's trigger for this one, scheduled at `now`: nil delivers at once.
    ///
    /// A date becomes the time from `now` until it, so it's the same moment wherever the person is.
    ///
    /// - Throws: ``NotificationError/invalidTrigger`` when it can never fire.
    func systemTrigger(now: Date) throws(NotificationError) -> UNNotificationTrigger? {
        try validate()
        if isDue(at: now) {
            return nil
        }
        switch self {
        case .immediately:
            return nil
        case .after(let interval, let repeats):
            return UNTimeIntervalNotificationTrigger(timeInterval: interval.timeInterval, repeats: repeats)
        case .date(let date):
            return UNTimeIntervalNotificationTrigger(timeInterval: date.timeIntervalSince(now), repeats: false)
        case .calendar(let components, let repeats):
            return UNCalendarNotificationTrigger(dateMatching: components, repeats: repeats)
        }
    }

    /// The trigger the system's `trigger` stands for, or nil for one this kit doesn't describe, such as a location's.
    ///
    /// An interval that doesn't repeat, and a date, which was scheduled as the time until it, read back as the
    /// ``date(_:)`` it delivers at.
    init?(_ trigger: UNNotificationTrigger?) {
        switch trigger {
        case nil:
            self = .immediately
        case let trigger as UNTimeIntervalNotificationTrigger:
            if !trigger.repeats, let date = trigger.nextTriggerDate() {
                self = .date(date)
            } else {
                self = .after(.seconds(trigger.timeInterval), repeats: trigger.repeats)
            }
        case let trigger as UNCalendarNotificationTrigger:
            self = .calendar(matching: trigger.dateComponents, repeats: trigger.repeats)
        default:
            return nil
        }
    }
}

extension NotificationRequest {
    /// The request as this kit describes it, or nil when its trigger is one this kit doesn't describe.
    init?(_ request: UNNotificationRequest) {
        guard let trigger = NotificationTrigger(request.trigger) else { return nil }
        self.init(id: request.identifier, content: NotificationContent(request.content), trigger: trigger)
    }
}

extension DeliveredNotification {
    init(_ notification: UNNotification) {
        self.init(
            id: notification.request.identifier,
            content: NotificationContent(notification.request.content),
            date: notification.date,
            isRemote: notification.request.trigger is UNPushNotificationTrigger
        )
    }
}

// MARK: Presentation and responses

extension UNNotificationPresentationOptions {
    init(_ presentation: ForegroundPresentation) {
        self = []
        if presentation.contains(.banner) { insert(.banner) }
        if presentation.contains(.list) { insert(.list) }
        if presentation.contains(.sound) { insert(.sound) }
        if presentation.contains(.badge) { insert(.badge) }
    }
}

extension NotificationEvent {
    /// The event for a response the system reports by its action's identifier and, for a text field, what was typed.
    init(actionIdentifier: String, text: String?, notification: DeliveredNotification) {
        switch actionIdentifier {
        case UNNotificationDefaultActionIdentifier:
            self = .opened(notification)
        case UNNotificationDismissActionIdentifier:
            self = .dismissed(notification)
        default:
            self = .action(actionIdentifier, notification, text: text)
        }
    }

    init(_ response: UNNotificationResponse) {
        self.init(
            actionIdentifier: response.actionIdentifier,
            text: (response as? UNTextInputNotificationResponse)?.userText,
            notification: DeliveredNotification(response.notification)
        )
    }
}
