import Foundation
import NamusKitCalls

/// The handle of a person in the history's tests: "zebra" is in every handle and name, so a log that wrote one would
/// show.
let sam = CallHandle("zebra-sam")
/// Another person.
let ana = CallHandle("zebra-ana")
/// A third person.
let lee = CallHandle("zebra-lee")

/// The date `seconds` after the tests' start.
func at(_ seconds: Double) -> Date {
    testStartDate.addingTimeInterval(seconds)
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
