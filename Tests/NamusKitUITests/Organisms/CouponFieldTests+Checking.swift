import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// A coupon field's check: Apply, the app's check of the code, and a check cancelled as the field goes away.
extension CouponFieldTests {
    @Test("Apply writes the tap, never the code, says \"In progress\", starts the check; not twice, nor with no code")
    func apply() {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        #expect(CouponFieldLook.tapApply(code: " SAVE10 ", isChecking: false, events: events, locale: Self.english,
                                         announcer: announcer))
        #expect(!CouponFieldLook.tapApply(code: "SAVE10", isChecking: true, events: events, locale: Self.english,
                                          announcer: announcer))
        #expect(!CouponFieldLook.tapApply(code: " \n", isChecking: false, events: events, locale: Self.english,
                                          announcer: announcer))
        #expect(heard.words == ["In progress"])
        #expect(log.written == [
            LogCoverageTests.Written(.info, "applyTapped"),
            LogCoverageTests.Written(.debug, "status value=checking")
        ])
        #expect(CouponFieldLook.trimmed(" SAVE10 \n") == "SAVE10")
    }

    @Test("The check gets the code; one that throws is written with its error and announced; a cancel is neither")
    func check() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        var checked: [String] = []
        let passed = await CouponFieldLook.run(
            { checked.append($0) },
            code: "SAVE10",
            events: events,
            locale: Self.english,
            announcer: announcer
        )
        #expect(!passed)
        #expect(checked == ["SAVE10"])
        let failed = await CouponFieldLook.run(
            { _ in throw CouponCheckFailure.offline },
            code: "SAVE10",
            events: events,
            locale: Self.english,
            announcer: announcer
        )
        #expect(failed)
        let cancelled = await CouponFieldLook.run(
            { _ in throw CancellationError() },
            code: "SAVE10",
            events: events,
            locale: Self.english,
            announcer: announcer
        )
        #expect(!cancelled)
        #expect(heard.words == ["Couldn't apply the code"])
        #expect(log.written == [LogCoverageTests.Written(.error, "applyFailed error=CouponCheckFailure.offline")])
    }

    /// A check that awaits a URL session throws `URLError(.cancelled)` when the field goes away mid-check.
    @Test("A check cancelled with the field's task, as a URL session reports it, is neither written nor announced")
    func cancelledByURLSession() async {
        let log = ComponentLog()
        let heard = HeardAnnouncements()
        let events = CouponFieldEvents(log: log.log)
        let announcer = Announcer { heard.announce($0) }
        let check = Task { @MainActor in
            await CouponFieldLook.run(
                { _ in throw URLError(.cancelled) },
                code: "SAVE10",
                events: events,
                locale: Self.english,
                announcer: announcer
            )
        }
        check.cancel()
        #expect(await check.value == false, "not a failure")
        #expect(log.written.isEmpty)
        #expect(heard.words.isEmpty)
    }
}
