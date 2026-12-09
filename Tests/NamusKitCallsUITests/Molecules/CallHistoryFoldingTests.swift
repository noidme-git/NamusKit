import Foundation
import NamusKitCalls
import Testing
@testable import NamusKitCallsUI

@Suite("Folding a history into entries")
struct CallHistoryFoldingTests {
    let folding = CallHistoryFolding(calendar: utc)

    func runs(_ records: [CallRecord]) -> [[UUID]] {
        folding.runs(of: records).map { $0.map(\.id) }
    }

    @Test("Calls in a row with one person, the same way, kind and outcome, on one day, are one entry")
    func foldsARun() {
        let records = [
            makeRecord(.unanswered, startAt: 300),
            makeRecord(.silenced, startAt: 200),
            makeRecord(.busy, startAt: 100)
        ]
        #expect(runs(records) == [records.map(\.id)])
    }

    @Test("Another outcome, direction, kind or person breaks a run")
    func breaks() {
        let records = [
            makeRecord(.unanswered, startAt: 600),
            makeRecord(.remoteHungUp, startAt: 500, connectedAt: 505),
            makeRecord(.unanswered, startAt: 400),
            makeRecord(.unanswered, direction: .outgoing, startAt: 300),
            makeRecord(.unanswered, hasVideo: true, startAt: 200),
            makeRecord(.unanswered, handle: ana, startAt: 100)
        ]
        #expect(runs(records) == records.map { [$0.id] })
    }

    @Test("A run doesn't fold a call with the same person in after someone else's")
    func notAcrossOthers() {
        let records = [
            makeRecord(.unanswered, startAt: 300),
            makeRecord(.unanswered, handle: ana, startAt: 200),
            makeRecord(.unanswered, startAt: 100)
        ]
        #expect(runs(records).count == 3)
    }

    @Test("A run doesn't cross midnight")
    func notAcrossDays() {
        let lateNight = makeRecord(.unanswered, startAt: 86_400 - 60)
        let nextMorning = makeRecord(.unanswered, startAt: 86_400 + 60)
        #expect(runs([nextMorning, lateNight]) == [[nextMorning.id], [lateNight.id]])
    }

    @Test("An empty history has no entries")
    func empty() {
        #expect(folding.runs(of: []).isEmpty)
    }
}
