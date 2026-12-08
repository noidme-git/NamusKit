import Foundation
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
            userInfo: Self.textValues(of: content.userInfo),
            interruptionLevel: InterruptionLevel(content.interruptionLevel),
            relevanceScore: content.relevanceScore
        )
    }

    /// A relevance score the system accepts: from 0 to 1, and 0 for one that isn't a number.
    static func clampedRelevance(_ score: Double) -> Double {
        score.isNaN ? 0 : min(max(score, 0), 1)
    }

    /// The values of `userInfo` at its top level that are text, numbers or Booleans, each as text, under keys that
    /// are text. Nested values, such as a push's `aps` dictionary, are left out.
    static func textValues(of userInfo: [AnyHashable: Any]) -> [String: String] {
        var values: [String: String] = [:]
        for (key, value) in userInfo {
            guard let key = key.base as? String else { continue }
            if let text = value as? String {
                values[key] = text
            } else if let number = value as? NSNumber {
                values[key] = CFGetTypeID(number) == CFBooleanGetTypeID()
                    ? (number.boolValue ? "true" : "false")
                    : number.stringValue
            }
        }
        return values
    }

    /// `current` with the text values changed from `old` to `new`: keys only `old` has are removed, keys whose value
    /// changed or that only `new` has are set, and everything else, nested values included, stays.
    static func userInfo(
        _ current: [AnyHashable: Any],
        changedFrom old: [String: String],
        to new: [String: String]
    ) -> [AnyHashable: Any] {
        var result = current
        for key in old.keys where new[key] == nil {
            result[key] = nil
        }
        for (key, value) in new where old[key] != value {
            result[key] = value
        }
        return result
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
    /// A date was scheduled as the time until it, so it reads back as ``after(_:repeats:)``.
    init?(_ trigger: UNNotificationTrigger?) {
        switch trigger {
        case nil:
            self = .immediately
        case let trigger as UNTimeIntervalNotificationTrigger:
            self = .after(.seconds(trigger.timeInterval), repeats: trigger.repeats)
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
