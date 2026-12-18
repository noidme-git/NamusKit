import NamusKitCore
import SwiftUI

/// What a permission screen offers for each status, its words, and what VoiceOver hears of it.
enum PermissionPromptLook {
    /// The one thing a permission screen offers a person.
    enum Action: Hashable, Sendable {
        /// Go on to the system's question: "Continue".
        case ask
        /// Change the answer where only the Settings app can: "Open Settings".
        case openSettings
    }

    /// What VoiceOver hears of the title: a heading, read first, by its own words.
    static let titleAccessibility = ViewAccessibility(traits: .isHeader)

    /// What VoiceOver hears of the symbol above the title: nothing, since the title says what it's for.
    static let symbolAccessibility = ViewAccessibility.hidden

    /// The action for `status`: before the system asked, going on to its question; after a no, or a part allowed,
    /// opening Settings, the one place the answer changes; none where it's allowed, or where the person can't change
    /// it.
    static func action(for status: PermissionStatus) -> Action? {
        switch status {
        case .notDetermined: .ask
        case .denied, .limited: .openSettings
        case .authorized, .restricted: nil
        }
    }

    /// What the screen says under its reasons for `status`: why there's no question to go on to, and what a person
    /// can still do; nil before the system asked, and once it's allowed.
    static func note(for status: PermissionStatus) -> LocalizedStringResource? {
        switch status {
        case .notDetermined, .authorized:
            nil
        case .denied:
            LocalizedStringResource(
                "It's turned off. You can turn it on in Settings.",
                bundle: #bundle,
                comment: """
                    Under the reasons on a screen that explains why an app wants the camera, photos, contacts or \
                    location, once the person has said no: where they can change that.
                    """
            )
        case .limited:
            LocalizedStringResource(
                "Only part of it is allowed. You can allow more in Settings.",
                bundle: #bundle,
                comment: """
                    Under the reasons on a screen that explains why an app wants something, such as the person's \
                    photos, when they allowed only some of it: where they can allow more.
                    """
            )
        case .restricted:
            LocalizedStringResource(
                "This device doesn't allow it, so it can't be turned on here.",
                bundle: #bundle,
                comment: """
                    Under the reasons on a screen that explains why an app wants something, such as the camera, when \
                    Screen Time or whoever manages the device doesn't allow it, and the person can't change that.
                    """
            )
        }
    }

    /// The words of `action`'s button. Never "Allow", which is the system's word in its own question.
    static func words(for action: Action) -> LocalizedStringResource {
        switch action {
        case .ask:
            LocalizedStringResource(
                "Continue",
                bundle: #bundle,
                comment: """
                    The button on a screen that explains why an app wants the camera, photos, contacts or location, \
                    which goes on to the system's own question. It never says Allow: the system's question does.
                    """
            )
        case .openSettings:
            LocalizedStringResource(
                "Open Settings",
                bundle: #bundle,
                comment: """
                    The button on a screen that explains why an app wants something the person turned off, which \
                    opens the app's page in the Settings app, where they can turn it on.
                    """
            )
        }
    }

    /// What Continue does: writes the tap, then runs `request`, which shows the system's question and waits for its
    /// answer, on the main actor, where the screen runs it.
    @MainActor
    static func ask(events: PermissionPromptEvents, request: @MainActor () async -> Void) async {
        events.continueTapped()
        await request()
    }

    /// What Open Settings does: writes the tap, with `status`, then runs `openSettings`.
    static func openSettings(status: PermissionStatus, events: PermissionPromptEvents, openSettings: () -> Void) {
        events.settingsTapped(status: status)
        openSettings()
    }
}

/// What a permission screen writes to the log, under "ui.permission-prompt": the status it shows with and each change
/// of it, Continue, and Open Settings. Never what it's for or the app's words.
struct PermissionPromptEvents {
    private let log: Log

    /// The category its entries carry.
    static let category = "ui.permission-prompt"

    /// Events written to `log`, under the screen's category.
    init(log: Log) {
        self.log = log.component(Self.category)
    }

    /// The screen showed, with the app's `status` then.
    func shown(status: PermissionStatus) {
        log.notice("shown status=\(name: status)")
    }

    /// A person tapped Continue, to go on to the system's question.
    func continueTapped() {
        log.info("continueTapped")
    }

    /// A person tapped Open Settings, with the app's `status` then.
    func settingsTapped(status: PermissionStatus) {
        log.info("settingsTapped status=\(name: status)")
    }

    /// The app's status changed, such as after the system's question was answered.
    func statusChanged(from old: PermissionStatus, to new: PermissionStatus) {
        log.debug("statusChanged from=\(name: old) to=\(name: new)")
    }
}
