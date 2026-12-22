import Foundation
import NamusKitCalls

/// Folds a history's calls into a calls list's entries: calls in a row with one person, the same way, of the same
/// kind and with the same outcome, on one day, are one entry with a count, as "Missed video call (3)".
struct CallHistoryFolding: Sendable {
    /// The calendar whose days a run of calls doesn't cross.
    var calendar: Calendar

    /// The runs of `records`, newest first, each newest first.
    func runs(of records: [CallRecord]) -> [[CallRecord]] {
        var runs: [[CallRecord]] = []
        for record in records {
            if let first = runs.last?.first, folds(record, into: first) {
                runs[runs.count - 1].append(record)
            } else {
                runs.append([record])
            }
        }
        return runs
    }

    /// Whether `record` joins the run that starts with `first`.
    private func folds(_ record: CallRecord, into first: CallRecord) -> Bool {
        record.handle == first.handle
            && record.direction == first.direction
            && record.hasVideo == first.hasVideo
            && record.outcome == first.outcome
            && calendar.isDate(record.startDate, inSameDayAs: first.startDate)
    }
}
