import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws an ``OptionSearchList`` with a search that finds nothing, changes its selection as the app would, then
    /// chooses, refuses and clears through the seams its rows and its "Clear All" call, and returns what it writes.
    static func driveOptionSearchList(_ log: Log) -> [Written] {
        let options = [
            FilterFacet.Option(id: appText, title: Text(verbatim: appText), isExclusive: true),
            FilterFacet.Option(id: "b", title: Text(verbatim: appText), searchTerms: [appText]),
            FilterFacet.Option(id: "c", title: Text(verbatim: appText), searchTerms: [appText]),
            FilterFacet.Option(id: "d", title: Text(verbatim: appText))
        ]
        func list(_ chosen: Set<String>) -> some View {
            OptionSearchList(
                title: Text(verbatim: appText),
                options: options,
                selection: .multiple(.constant(chosen), limit: nil),
                query: "zz"
            )
            .frame(width: 320, height: 480)
            .log(log)
        }
        let stage = Stage(list(["b"]))
        stage.show(list(["b", "c"]))
        let chosen = HeldValue<Set<String>>(["b"])
        let selection = OptionSelection.multiple(chosen.binding, limit: 2)
        let events = OptionSearchListEvents(log: log)
        SearchableChoiceListLook.toggle("c", at: 2, selection: selection, options: options, events: events)
        SearchableChoiceListLook.toggle(appText, at: 0, selection: selection, options: options, events: events)
        SearchableChoiceListLook.toggle("b", at: 1, selection: selection, options: options, events: events)
        let full = HeldValue<Set<String>>(["b"])
        let capped = OptionSelection.multiple(full.binding, limit: 1)
        SearchableChoiceListLook.toggle("c", at: 2, selection: capped, options: options, events: events)
        SearchableChoiceListLook.clearAll(.multiple(full.binding, limit: nil), events: events)
        return [
            Written(.notice, "shown count=4"),
            Written(.warning, "unsearchable count=1"),
            Written(.debug, "nothingFound"),
            Written(.debug, "chosenCount count=2"),
            Written(.info, "toggled index=2 isOn=true"),
            Written(.info, "exclusiveChosen index=0"),
            Written(.info, "toggled index=1 isOn=true"),
            Written(.warning, "limitReached limit=1"),
            Written(.info, "cleared count=1")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``PeoplePicker`` with a search that finds no one, changes its selection as the app would, then chooses,
    /// refuses, takes out and clears through the seams its rows, its chosen faces and its "Clear All" call, and returns
    /// what it writes.
    static func drivePeoplePicker(_ log: Log) -> [Written] {
        let people = [
            PeoplePicker.Person(
                id: appText,
                name: appText,
                detail: Text(verbatim: appText),
                otherSearchTerms: [appText]
            ),
            PeoplePicker.Person(id: "b", name: appText, photo: ImageReference(id: appText))
        ]
        func picker(_ chosen: Set<String>) -> some View {
            PeoplePicker(
                title: Text(verbatim: appText),
                people: people,
                selection: .constant(chosen),
                limit: nil,
                query: "zz"
            )
            .frame(width: 360, height: 560)
            .log(log)
        }
        let stage = Stage(picker([appText]))
        stage.show(picker([appText, "b"]))
        let chosen = HeldValue<Set<String>>([])
        let selection = OptionSelection.multiple(chosen.binding, limit: 1)
        let events = PeoplePickerEvents(log: log)
        SearchableChoiceListLook.toggle(appText, at: 0, selection: selection, options: people, events: events)
        SearchableChoiceListLook.toggle("b", at: 1, selection: selection, options: people, events: events)
        PeoplePickerLook.remove(appText, at: 0, selection: selection, people: people, events: events)
        chosen.value = [appText, "b"]
        SearchableChoiceListLook.clearAll(.multiple(chosen.binding, limit: nil), events: events)
        return [
            Written(.notice, "shown count=2"),
            Written(.debug, "nothingFound"),
            Written(.debug, "chosenCount count=2"),
            Written(.info, "toggled index=0 isOn=true"),
            Written(.warning, "limitReached limit=1"),
            Written(.info, "removed index=0"),
            Written(.info, "cleared count=2")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``ThreadRow`` about an item, then opens it and runs its actions through the seams its tap, its swipes,
    /// its named actions, its menu and the app's menu items call, and returns what it writes.
    static func driveThreadRow(_ log: Log) -> [Written] {
        // A row about an item for sale: nothing of the item, its title, picture or price, is written.
        let thread = ThreadSummary(
            id: appText,
            title: appText,
            subject: ThreadSummary.Subject(
                Text(verbatim: appText),
                image: ImageReference(id: appText),
                price: Pricing(amount: 499, currencyCode: "INR")
            ),
            lastItem: .init(excerpt: Text(verbatim: appText), author: Text(verbatim: appText), date: .now),
            unreadCount: 2
        )
        let items = [MenuAction(id: appText, String(appText)) {}]
        _ = Stage(
            ThreadRow(thread, actions: Set(ThreadAction.allCases), menuItems: items) {} perform: { _ in }
                .frame(width: 360)
                .log(log)
        )
        let events = ThreadRowEvents(log: log)
        ThreadRowLook.open(appText, events: events) {}
        ThreadRowLook.perform(.archive, from: .swipe, events: events) { _ in }
        ThreadRowLook.perform(.markRead, from: .action, events: events) { _ in }
        ThreadRowLook.perform(.pin, from: .menu, events: events) { _ in }
        ThreadRowLook.run(menuItem: appText, in: items, events: events)
        return [
            Written(.info, "opened id=<redacted>"),
            Written(.info, "swipeAction kind=archive source=swipe"),
            Written(.info, "swipeAction kind=markRead source=action"),
            Written(.info, "contextAction kind=pin"),
            Written(.info, "menuItemChosen index=0")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``NotificationRow``, then opens and deletes it through the seams its tap and its Delete action call,
    /// and returns what it writes.
    static func driveNotificationRow(_ log: Log) -> [Written] {
        _ = Stage(
            NotificationRow(Text(verbatim: appText), id: appText, date: .now, isUnread: true) {
                Text(verbatim: appText)
            } onOpen: {}
            .log(log)
        )
        let events = NotificationRowEvents(log: log)
        NotificationRowLook.open(appText, events: events) {}
        NotificationRowLook.delete(appText, events: events) {}
        return [
            Written(.info, "opened id=<redacted>"),
            Written(.info, "deleted id=<redacted>")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``PermissionPrompt`` before the system asked, then after a no, and runs Open Settings through the seam
    /// its button calls, and returns what it writes. Continue's seam is async, so its test drives it.
    static func drivePermissionPrompt(_ log: Log) -> [Written] {
        func prompt(_ status: PermissionStatus) -> some View {
            PermissionPrompt(Text(verbatim: appText), systemImage: "camera.fill", status: status) {
                Text(verbatim: appText)
            } request: {
            } openSettings: {
            }
            .frame(width: 360, height: 640)
            .log(log)
        }
        let stage = Stage(prompt(.notDetermined))
        stage.show(prompt(.denied))
        PermissionPromptLook.openSettings(status: .denied, events: PermissionPromptEvents(log: log)) {}
        return [
            Written(.notice, "shown status=notDetermined"),
            Written(.debug, "statusChanged from=notDetermined to=denied"),
            Written(.info, "settingsTapped status=denied")
        ]
    }
}

extension LogCoverageTests {
    /// Draws a ``ReportForm`` and returns what it writes as it shows, then closes the sheet `reportSheet` presents it
    /// in by its close button, through the seam the sheet calls, before anything was sent. Sending is async, so its
    /// tests drive the seam its button calls: the tap, sending, sent, details missing and a failure.
    static func driveReportForm(_ log: Log) -> [Written] {
        let reasons = [ReportForm.Reason(id: appText, title: Text(verbatim: appText))]
        _ = Stage(
            ReportForm(Text(verbatim: appText), reasons: reasons) { _, _ in }
                .frame(width: 360, height: 640)
                .log(log)
        )
        var sheet = ReportSheetState()
        sheet.closing = .closeButton
        ReportSheetLook.closed(&sheet, events: ReportFormEvents(log: log))
        return [Written(.notice, "shown reasons=1"), Written(.info, "closed source=closeButton report=notSent")]
    }

    /// Draws a ``RailSplit`` whose items are identified with the app's text, with the chosen one's pane failed, then
    /// chooses another and tries again through the seams its entries and Try Again call, and returns what it writes.
    static func driveRailSplit(_ log: Log) -> [Written] {
        struct Item: Identifiable {
            let id: String
        }
        let items = [Item(id: appText), Item(id: "second")]
        _ = Stage(
            RailSplit(
                items: items,
                selection: .constant(appText),
                phase: .failed,
                failure: Text(verbatim: appText),
                onRetry: {},
                entry: { item in Text(verbatim: item.id) },
                pane: { item in Text(verbatim: item.id) }
            )
            .frame(width: 360, height: 480)
            .log(log)
        )
        let events = RailSplitEvents(log: log)
        let selection = HeldValue(appText)
        RailSplitLook.choose("second", at: 1, selection: selection.binding, events: events)
        RailSplitLook.retry(events: events) {}
        return [
            Written(.warning, "paneFailed index=0"),
            Written(.info, "chosen index=1"),
            Written(.info, "retryTapped")
        ]
    }
}
