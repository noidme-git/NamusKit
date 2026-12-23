import Foundation
import NamusKitModeration
import Testing

/// An operator's decision: when its appeal may be made, and the decision as written.
struct ModerationDecisionTests {
    typealias Appeal = ModerationDecision.Appeal

    static let deadline = Date(timeIntervalSince1970: 1_800_000_000)

    @Test("An open appeal may be made before its deadline, and not at it or after")
    func openUntilTheDeadline() {
        let appeal = Appeal(deadlineDate: Self.deadline, state: .open)
        #expect(appeal.isOpen(at: Self.deadline.addingTimeInterval(-1)))
        #expect(appeal.isOpen(at: Self.deadline) == false)
        #expect(appeal.isOpen(at: Self.deadline.addingTimeInterval(1)) == false)
    }

    @Test("An open appeal with no deadline may be made at any time")
    func noDeadline() {
        #expect(Appeal(state: .open).isOpen(at: Self.deadline.addingTimeInterval(400 * 86_400)))
    }

    @Test(
        "An appeal already made or decided can't be made again",
        arguments: [Appeal.State.pending, .upheld, .overturned]
    )
    func closedStates(_ state: Appeal.State) {
        let appeal = Appeal(deadlineDate: Self.deadline, state: state)
        #expect(appeal.isOpen(at: Self.deadline.addingTimeInterval(-60)) == false)
    }

    @Test("A decision reads back as it was written, its outcome, reasons and appeal by name")
    func coding() throws {
        let outsideRoute = try #require(URL(string: "https://example.org/appeals"))
        let caseNumber = try #require(ReportTicket.Number(rawValue: "R-HXPY-SYS5-60XV"))
        let decision = ModerationDecision(
            outcome: .amended,
            reasons: [ModerationDecision.Reason(id: "wrong-category", title: "In the wrong place", details: "Moved")],
            decidedDate: Self.deadline.addingTimeInterval(-86_400),
            isAutomated: true,
            appeal: Appeal(deadlineDate: Self.deadline, state: .open, outsideRoute: outsideRoute),
            caseNumber: caseNumber
        )
        let data = try JSONEncoder().encode(decision)
        #expect(try JSONDecoder().decode(ModerationDecision.self, from: data) == decision)
        let object = try #require(try JSONSerialization.jsonObject(with: data) as? [String: Any])
        #expect(object["outcome"] as? String == "amended")
        #expect(object["caseNumber"] as? String == "R-HXPY-SYS5-60XV")
        #expect((object["appeal"] as? [String: Any])?["state"] as? String == "open")
    }

    @Test("A decision's outcomes and an appeal's states are written by name")
    func names() {
        #expect(ModerationDecision.Outcome.allCases.map(\.rawValue) == [
            "approved", "rejected", "removed", "restricted", "amended", "reinstated", "dismissed"
        ])
        #expect(Appeal.State.allCases.map(\.rawValue) == ["open", "pending", "upheld", "overturned"])
    }
}
