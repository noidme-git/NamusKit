import Foundation
import NamusKitCalls
import NamusKitCallsUI

/// The date the tests' clocks start at: NamusKitTesting's `ManualClock` default, 1 January 2026, 00:00 UTC.
let testStartDate = Date(timeIntervalSince1970: 1_767_225_600)

/// The date `seconds` after the tests' start.
func at(_ seconds: Double) -> Date {
    testStartDate.addingTimeInterval(seconds)
}

/// A Gregorian calendar in UTC, so days break at the same moment wherever the tests run.
let utc: Calendar = {
    var calendar = Calendar(identifier: .gregorian)
    calendar.timeZone = TimeZone(identifier: "UTC") ?? .gmt
    return calendar
}()

/// The handle of a person the tests' directory knows: "zebra" is in every handle and name, so a log that wrote one
/// would show.
let sam = CallHandle("zebra-sam")
/// Another person the directory knows.
let ana = CallHandle("zebra-ana")
/// A third person the directory knows.
let lee = CallHandle("zebra-lee")
/// Someone the directory doesn't know.
let stranger = CallHandle("zebra-stranger")

/// A directory of the tests' people by their handles, with names that hold "Zebra".
struct TestDirectory: ParticipantDirectory {
    var names: [CallHandle: String] = [sam: "Zebra Sam", ana: "Zebra Ana", lee: "Zebra Lee"]

    func participant(for handle: CallHandle) -> ParticipantSummary? {
        names[handle].map { ParticipantSummary(name: $0, colorSeed: "seed-\(handle.value)") }
    }
}

/// A call in `state`, for tests of values: `connectedAt` and `endedAt` are seconds after the tests' start.
func makeCall(
    _ state: CallState,
    direction: Call.Direction = .outgoing,
    handle: CallHandle = sam,
    displayName: String? = nil,
    hasVideo: Bool = false,
    isMuted: Bool = false,
    connectedAt: Double? = nil,
    endedAt: Double? = nil,
    id: UUID = UUID()
) -> Call {
    Call(
        id: id,
        direction: direction,
        handle: handle,
        displayName: displayName,
        hasVideo: hasVideo,
        state: state,
        isMuted: isMuted,
        connectedDate: connectedAt.map(at),
        endedDate: endedAt.map(at)
    )
}

/// A record of a call that ended, for tests of the history: times are seconds after the tests' start.
func makeRecord(
    _ reason: CallEndReason,
    direction: Call.Direction = .incoming,
    handle: CallHandle = sam,
    hasVideo: Bool = false,
    startAt: Double,
    connectedAt: Double? = nil,
    endedAt: Double? = nil,
    claimedName: String? = nil,
    id: UUID = UUID()
) -> CallRecord {
    CallRecord(
        id: id,
        handle: handle,
        claimedName: claimedName,
        direction: direction,
        hasVideo: hasVideo,
        startDate: at(startAt),
        connectedDate: connectedAt.map(at),
        endedDate: at(endedAt ?? startAt + 30),
        endReason: reason
    )
}

/// What one end reason gives for each direction, as a row in a table of expectations.
struct ReasonRow<Value: Sendable>: Sendable {
    let reason: CallEndReason
    let incoming: Value
    let outgoing: Value

    init(_ reason: CallEndReason, _ incoming: Value, _ outgoing: Value) {
        self.reason = reason
        self.incoming = incoming
        self.outgoing = outgoing
    }
}
