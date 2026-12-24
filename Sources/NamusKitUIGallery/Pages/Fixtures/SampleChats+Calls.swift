import Foundation
import NamusKitUI

/// One call in the made-up call history: who it was with, which way it went, voice or video, how it ended, how many
/// times in a row, when, and how long it lasted.
struct SampleCall: Sendable, Equatable, Identifiable {
    /// The call's identifier.
    let id: String
    /// Who it was with: a person, or a group.
    let subject: SampleChatSubject
    /// Whether the person made it or took it.
    let direction: CallSummary.Direction
    /// Whether it had video.
    var hasVideo = false
    /// How it ended.
    let outcome: CallSummary.Outcome
    /// How many calls in a row it stands for.
    var callCount = 1
    /// When it was.
    let date: Date
    /// How long it lasted, for one answered.
    var duration: Duration?
}

extension SampleChats {
    /// The person's calls at `now`, newest first: missed, repeated, made and taken, voice and video, with one person
    /// and with a group, and a stranger's.
    static func calls(at now: Date) -> [SampleCall] {
        func ago(_ minutes: Double) -> Date {
            now.addingTimeInterval(-minutes * 60)
        }
        return [
            SampleCall(
                id: "k1", subject: .person(featured), direction: .incoming, hasVideo: true, outcome: .missed,
                date: ago(25)
            ),
            SampleCall(
                id: "k2", subject: .person(contact("c102")), direction: .incoming, outcome: .missed, callCount: 3,
                date: ago(120)
            ),
            SampleCall(
                id: "k3", subject: .person(contact("c103")), direction: .outgoing, outcome: .answered, date: ago(300),
                duration: .seconds(272)
            ),
            SampleCall(
                id: "k4", subject: .person(contact("c104")), direction: .incoming, outcome: .declined, date: ago(1_440)
            ),
            SampleCall(
                id: "k5", subject: .person(contact("c106")), direction: .outgoing, hasVideo: true, outcome: .answered,
                date: ago(1_620), duration: .seconds(725)
            ),
            SampleCall(
                id: "k6", subject: .person(contact("c107")), direction: .outgoing, outcome: .unanswered,
                date: ago(2_880)
            ),
            SampleCall(
                id: "k7", subject: .group(group("g201")), direction: .incoming, outcome: .answered, date: ago(4_320),
                duration: .seconds(1_870)
            ),
            SampleCall(
                id: "k8", subject: .person(contact("c110")), direction: .incoming, outcome: .missed, date: ago(5_760)
            )
        ]
    }
}
