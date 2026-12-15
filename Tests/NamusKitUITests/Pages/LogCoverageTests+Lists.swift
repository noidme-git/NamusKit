import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// Draws an ``OptionSearchList`` with a search that finds nothing, changes its selection as the app would, then
    /// chooses, refuses and clears through the seams its rows and its "Clear all" call, and returns what it writes.
    static func driveOptionSearchList(_ log: Log) -> [Written] {
        let options = [
            FilterFacet.Option(id: appText, title: Text(verbatim: appText), isExclusive: true),
            FilterFacet.Option(id: "b", title: Text(verbatim: appText), searchTerms: [appText]),
            FilterFacet.Option(id: "c", title: Text(verbatim: appText), searchTerms: [appText])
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
        OptionSearchListLook.toggle("c", at: 2, selection: selection, options: options, events: events)
        OptionSearchListLook.toggle(appText, at: 0, selection: selection, options: options, events: events)
        OptionSearchListLook.toggle("b", at: 1, selection: selection, options: options, events: events)
        let full = HeldValue<Set<String>>(["b"])
        let capped = OptionSelection.multiple(full.binding, limit: 1)
        OptionSearchListLook.toggle("c", at: 2, selection: capped, options: options, events: events)
        OptionSearchListLook.clearAll(.multiple(full.binding, limit: nil), events: events)
        return [
            Written(.notice, "shown count=3"),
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
    /// Draws a ``ReportForm`` and returns what it writes as it shows. Sending is async, so its tests drive the seam its
    /// button calls: the tap, sending, sent, details missing and a failure.
    static func driveReportForm(_ log: Log) -> [Written] {
        let reasons = [ReportForm.Reason(id: appText, title: Text(verbatim: appText))]
        _ = Stage(
            ReportForm(Text(verbatim: appText), reasons: reasons) { _, _ in }
                .frame(width: 360, height: 640)
                .log(log)
        )
        return [Written(.notice, "shown reasons=1")]
    }
}
