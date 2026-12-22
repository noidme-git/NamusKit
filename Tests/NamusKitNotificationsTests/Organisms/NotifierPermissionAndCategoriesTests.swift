import Foundation
import Testing
@testable import NamusKitNotifications

@Suite("Permission and categories", .timeLimit(.minutes(1)))
struct NotifierPermissionAndCategoriesTests {
    // MARK: Permission

    @Test(arguments: [NotificationAuthorization.authorized, .denied])
    func askingReturnsThePersonsAnswer(answer: NotificationAuthorization) async throws {
        let scheduler = InMemoryNotificationScheduler(answer: answer)
        let notifier = Notifier(scheduler: scheduler)
        #expect(await notifier.authorization == .notDetermined)

        let authorization = try await notifier.requestAuthorization()

        #expect(authorization == answer)
        #expect(await notifier.authorization == answer)
        #expect(scheduler.authorizationRequests == [.standard])
    }

    @Test func thePersonIsAskedOnlyOnce() async throws {
        let scheduler = InMemoryNotificationScheduler(answer: .denied)
        let notifier = Notifier(scheduler: scheduler)
        _ = try await notifier.requestAuthorization()

        scheduler.answer = .authorized
        let again = try await notifier.requestAuthorization()

        #expect(again == .denied)
    }

    @Test func provisionalPermissionComesWithoutAskingUntilTheAppAsksForMore() async throws {
        let scheduler = InMemoryNotificationScheduler(answer: .authorized)
        let notifier = Notifier(scheduler: scheduler)

        let quiet = try await notifier.requestAuthorization([.alert, .sound, .provisional])
        #expect(quiet == .provisional)
        #expect(quiet.allowsDelivery)

        let full = try await notifier.requestAuthorization([.alert, .sound])
        #expect(full == .authorized)
        #expect(scheduler.authorizationRequests == [[.alert, .sound, .provisional], [.alert, .sound]])
    }

    @Test func anAppThatCantAskIsTold() async throws {
        let scheduler = InMemoryNotificationScheduler()
        scheduler.failure = .notAllowed
        let notifier = Notifier(scheduler: scheduler)

        await #expect(throws: NotificationError.notAllowed) {
            try await notifier.requestAuthorization()
        }
    }

    @Test func onlyAuthorizedAndProvisionalDeliver() {
        let delivering = NotificationAuthorization.allCases.filter(\.allowsDelivery)
        #expect(Set(delivering) == [.authorized, .provisional])
    }

    // MARK: Categories

    @Test func categoriesAreSetTogether() async throws {
        let scheduler = InMemoryNotificationScheduler()
        let notifier = Notifier(scheduler: scheduler)
        let snooze = NotificationAction(id: "snooze", title: "Snooze")
        let reminder = NotificationCategory(id: "reminder", actions: [snooze])

        await notifier.setCategories([.message, reminder])

        #expect(scheduler.categories == [.message, reminder])
    }

    @Test func aCategoryOrActionWithTheSameIdentifierCountsOnceTheLastWinningInPlace() async throws {
        let scheduler = InMemoryNotificationScheduler()
        let notifier = Notifier(scheduler: scheduler)
        let first = NotificationCategory(id: "message", actions: [NotificationAction(id: "reply", title: "Reply")])
        let other = NotificationCategory(id: "reminder")
        let last = NotificationCategory(
            id: "message",
            actions: [
                NotificationAction(id: "reply", title: "Answer"),
                NotificationAction(id: "mark-read", title: "Mark as Read"),
                NotificationAction(id: "reply", title: "Reply")
            ]
        )

        await notifier.setCategories([first, other, last])

        #expect(scheduler.categories.map(\.id) == ["message", "reminder"])
        #expect(scheduler.categories[0].actions.map(\.id) == ["reply", "mark-read"])
        #expect(scheduler.categories[0].actions[0].title == "Reply")
    }

    @Test func settingTheSameCategoriesAgainDoesNothing() async throws {
        let scheduler = TestScheduler()
        let notifier = Notifier(scheduler: scheduler)
        let reminder = NotificationCategory(id: "reminder")

        await notifier.setCategories([.message, reminder])
        await notifier.setCategories([reminder, .message])
        #expect(scheduler.categoryUpdates == 1)

        await notifier.setCategories([.message])
        #expect(scheduler.categoryUpdates == 2)
        #expect(scheduler.inner.categories == [.message])
    }

    @Test func actionsNeedTheDeviceUnlockedUnlessTheySayOtherwise() {
        let reply = NotificationAction(id: "reply", title: "Reply", textInput: .init(buttonTitle: "Send"))
        let snooze = NotificationAction(id: "snooze", title: "Snooze", requiresUnlock: false)

        #expect(reply.requiresUnlock)
        #expect(!reply.opensApp)
        #expect(!reply.isDestructive)
        #expect(!snooze.requiresUnlock)
    }
}
