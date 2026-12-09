import NamusKitNotifications
import NamusKitPlaces
import NamusKitUI
import Testing
@testable import NamusKitOnboardingUI

@Suite("Each permission is read and asked for through the kit that needs it")
struct PermissionSourceTests {
    // MARK: Notifications

    @Test("Notifications are read and asked for through the notifier, with the options given")
    func notificationsThroughTheNotifier() async throws {
        let scheduler = InMemoryNotificationScheduler(answer: .denied)
        let source = NotificationPermissionSource(notifier: Notifier(scheduler: scheduler))
        #expect(source.permission == .notifications)
        #expect(await source.status == .notDetermined)
        #expect(try await source.request() == .denied)
        #expect(await source.status == .denied)
        #expect(scheduler.authorizationRequests == [.standard])
    }

    @Test("Asking for quiet notifications reads as limited")
    func provisionalNotifications() async throws {
        let scheduler = InMemoryNotificationScheduler()
        let source = NotificationPermissionSource(
            notifier: Notifier(scheduler: scheduler),
            options: [.alert, .provisional]
        )
        #expect(try await source.request() == .limited)
        #expect(scheduler.authorizationRequests == [[.alert, .provisional]])
    }

    @Test("A notifier that can't ask throws its error")
    func notificationsFailure() async {
        let scheduler = InMemoryNotificationScheduler()
        scheduler.failure = .notAllowed
        let source = NotificationPermissionSource(notifier: Notifier(scheduler: scheduler))
        await #expect(throws: NotificationError.notAllowed) {
            try await source.request()
        }
    }

    // MARK: Location

    @Test("Location is asked for while in use, through the locator")
    func locationThroughTheLocator() async throws {
        let places = ScriptedLocationSource()
        let source = LocationPermissionSource(locator: Locator(source: places))
        #expect(source.permission == .location)
        #expect(await source.status == .notDetermined)
        #expect(try await source.request() == .authorized)
        #expect(places.authorizationRequests == [.whileInUse])
    }

    @Test("Location without Precise Location reads as limited")
    func reducedLocation() async throws {
        let places = ScriptedLocationSource(
            answer: LocationAuthorization(access: .granted(.whileInUse), accuracy: .reduced)
        )
        let source = LocationPermissionSource(locator: Locator(source: places))
        #expect(try await source.request() == .limited)
    }

    @Test("Location Services off for the whole device reads as restricted, with no prompt")
    func locationServicesOff() async throws {
        let places = ScriptedLocationSource(authorization: LocationAuthorization(access: .servicesOff))
        let source = LocationPermissionSource(locator: Locator(source: places))
        #expect(await source.status == .restricted)
    }

    // MARK: The stand-in

    @Test("The stand-in shows its prompt only while the system could ask")
    func scriptedPromptsOnce() async throws {
        let source = ScriptedPermissionSource(.contacts, answer: .limited)
        #expect(try await source.request() == .limited)
        #expect(try await source.request() == .limited)
        #expect(source.requestCount == 2)
        #expect(source.promptCount == 1)
    }

    @Test("The stand-in asks for quiet notifications in full")
    func scriptedProvisional() async throws {
        let source = ScriptedPermissionSource(.notifications, status: .limited)
        #expect(try await source.request() == .authorized)
        #expect(source.promptCount == 1)
    }

    @Test("The stand-in's failure leaves the status as it was")
    func scriptedFailure() async {
        let source = ScriptedPermissionSource(.location)
        source.failure = PromptUnavailable()
        await #expect(throws: PromptUnavailable.self) {
            try await source.request()
        }
        #expect(await source.status == .notDetermined)
        #expect(source.requestCount == 1)
        #expect(source.promptCount == 0)
    }

    @Test("The stand-in's status changes as in Settings")
    func scriptedSettings() async {
        let source = ScriptedPermissionSource(.location, status: .denied)
        source.setStatus(.authorized)
        #expect(await source.status == .authorized)
    }
}
