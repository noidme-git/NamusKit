import NamusKitCore
import SwiftUI
@testable import NamusKitUI

/// The components people enter codes, choose and confirm with, and the allowance meter: each drawn under the log and
/// changed as an app changes it, with its actions run through the seams its views call.
extension LogCoverageTests {
    static func driveCouponField(_ log: Log) -> [Written] {
        func field(_ status: CouponField.Status) -> some View {
            CouponField(code: .constant(appText), status: status, label: Text(verbatim: appText)) { _ in } remove: {}
                .environment(\.announcer, Announcer { _ in })
                .log(log)
        }
        let stage = Stage(field(.unapplied))
        stage.show(field(.rejected(.notEligible, message: Text(verbatim: appText))))
        stage.show(field(.applied(message: Text(verbatim: appText))))
        let events = CouponFieldEvents(log: log)
        _ = CouponFieldLook.tapApply(
            code: appText,
            isChecking: false,
            events: events,
            locale: Locale(identifier: "en"),
            announcer: Announcer { _ in }
        )
        // A tap while a check runs, or with nothing typed, writes nothing.
        _ = CouponFieldLook.tapApply(
            code: appText,
            isChecking: true,
            events: events,
            locale: Locale(identifier: "en"),
            announcer: Announcer { _ in }
        )
        _ = CouponFieldLook.tapApply(
            code: "  ",
            isChecking: false,
            events: events,
            locale: Locale(identifier: "en"),
            announcer: Announcer { _ in }
        )
        CouponFieldLook.remove(events: events) {}
        // The check that throws runs asynchronously: CouponFieldTests drives it through the same seam.
        events.applyFailed(CouponCheckFailure.offline)
        return [
            Written(.warning, "rejected reason=notEligible"),
            Written(.debug, "status value=applied"),
            Written(.info, "applyTapped"),
            Written(.debug, "status value=checking"),
            Written(.info, "removeTapped"),
            Written(.error, "applyFailed error=CouponCheckFailure.offline")
        ]
    }

    static func driveNumberPad(_ log: Log) -> [Written] {
        func pad(_ code: String, rejections: Int = 0, lockedUntil: Date? = nil) -> some View {
            NumberPad(code: .constant(code), length: 4, rejections: rejections, lockedUntil: lockedUntil) {}
                .environment(\.announcer, Announcer { _ in })
                .log(log)
        }
        let stage = Stage(pad(""))
        stage.show(pad("1"))
        stage.show(pad("1234"))
        stage.show(pad("1234", rejections: 1))
        // Locked after too many attempts, then drawn past the lockout's end.
        stage.show(pad("1234", rejections: 1, lockedUntil: Date.now.addingTimeInterval(300)))
        stage.show(pad("1234", rejections: 1, lockedUntil: Date.now.addingTimeInterval(-60)))
        let events = NumberPadEvents(log: log)
        let code = HeldValue("12")
        // A digit changes only the code, which the pad writes as its count changes.
        NumberPadLook.press(.digit(3), code: code.binding, length: 4, events: events, onBiometrics: nil)
        NumberPadLook.press(.delete, code: code.binding, length: 4, events: events, onBiometrics: nil)
        NumberPadLook.press(.biometrics, code: code.binding, length: 4, events: events) {}
        return [
            Written(.debug, "entered count=1"),
            Written(.debug, "entered count=4"),
            Written(.info, "completed"),
            Written(.warning, "rejected"),
            Written(.debug, "lockChanged isLocked=true"),
            Written(.debug, "lockChanged isLocked=false"),
            Written(.info, "deleteTapped"),
            Written(.info, "biometricsTapped")
        ]
    }

    static func drivePollOptionRow(_ log: Log) -> [Written] {
        func row(isChosen: Bool) -> some View {
            PollOptionRow(
                PollOption(id: appText, title: Text(verbatim: appText), voteCount: 3, isChosen: isChosen),
                total: 7,
                index: 2
            ) {}
            .log(log)
        }
        let stage = Stage(row(isChosen: false))
        stage.show(row(isChosen: true))
        PollOptionRowLook.tap(index: 2, events: PollOptionRowEvents(log: log)) {}
        return [
            Written(.debug, "chosen isOn=true index=2"),
            Written(.info, "tapped index=2")
        ]
    }

    static func driveSuggestionChips(_ log: Log) -> [Written] {
        func chips(_ count: Int) -> some View {
            SuggestionChips(Array(repeating: appText, count: count)) { _ in }
                .log(log)
        }
        let stage = Stage(chips(2))
        stage.show(chips(3))
        SuggestionChipsLook.choose(1, events: SuggestionChipsEvents(log: log)) { _ in }
        return [
            Written(.debug, "shown count=2"),
            Written(.debug, "shown count=3"),
            Written(.info, "chosen index=1")
        ]
    }

    static func driveTabStrip(_ log: Log) -> [Written] {
        // Drawing it writes nothing; a choice goes through the seam its tabs call, and the chosen tab writes nothing.
        let tabs = [appText, appText + " 2", appText + " 3"]
        func strip(_ style: TabStrip<String>.Style) -> some View {
            TabStrip(selection: .constant(tabs[0]), tabs: tabs, style: style) { Text(verbatim: $0) }
                .log(log)
        }
        let stage = Stage(strip(.chips))
        stage.show(strip(.underline))
        let events = TabStripEvents(log: log)
        TabStripLook.choose(2, in: tabs, selection: .constant(tabs[0]), writeChoice: events.chosen)
        TabStripLook.choose(0, in: tabs, selection: .constant(tabs[0]), writeChoice: events.chosen)
        return [Written(.info, "chosen index=2")]
    }

    static func driveHoldToConfirmButton(_ log: Log) -> [Written] {
        // Drawing it writes nothing; the hold's progress and the question go through the seams its views call.
        _ = Stage(HoldToConfirmButton(appText, confirmationTitle: Text(verbatim: appText)) {}.log(log))
        let events = HoldToConfirmButtonEvents(log: log)
        HoldToConfirmLook.report(.began, events: events)
        HoldToConfirmLook.report(.letGo(progress: 0.6), events: events)
        // A hold that runs its time reports only that it began, then confirms.
        HoldToConfirmLook.report(.began, events: events)
        HoldToConfirmLook.confirm(source: .hold, events: events) {}
        HoldToConfirmLook.confirm(source: .accessibility, events: events) {}
        return [
            Written(.debug, "holdBegan"),
            Written(.debug, "holdCancelled band=2"),
            Written(.debug, "holdBegan"),
            Written(.info, "confirmed source=hold"),
            Written(.info, "confirmed source=accessibility")
        ]
    }

    static func driveQuotaMeter(_ log: Log) -> [Written] {
        func meter(_ quota: Quota) -> some View {
            QuotaMeter(quota, noun: Text(verbatim: appText)).log(log)
        }
        let stage = Stage(meter(.limited(remaining: 3, total: 5)))
        stage.show(meter(.limited(remaining: 2, total: 5)))
        stage.show(meter(.limited(remaining: 0, total: 5)))
        stage.show(meter(.unlimited))
        return [
            Written(.debug, "shown band=some"),
            Written(.debug, "shown band=none"),
            Written(.warning, "exhaustedShown"),
            Written(.debug, "shown band=unlimited")
        ]
    }
}
