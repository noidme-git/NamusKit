import NamusKitCore
import SwiftUI
import Testing
@testable import NamusKitUI

/// Content with controls of its own in a bubble: a poll's options, a voice message's player, a file's Download.
///
/// The bubble read whatever it held as one element, so a poll's question, options and counts merged into one long
/// label: VoiceOver couldn't move to an option, hear that it was chosen, or seek a voice message.
extension BubbleTests {
    /// What VoiceOver hears of a bubble whose content keeps its controls apart: a group, read first in its row.
    static let group = ViewAccessibility(element: .container, sortPriority: 1)

    /// Whether `accessibility` is a bubble read as one element, first in its row.
    static func isOneElement(_ accessibility: ViewAccessibility) -> Bool {
        accessibility.element == .combined && accessibility.sortPriority > 0
    }

    @Test("A poll in a bubble keeps its options apart; the time offers the bubble's Try Again and Reply")
    func pollKeptApart() async throws {
        let log = ComponentLog()
        var retried = 0
        var replied = 0
        let drawn = DrawnAccessibility(
            Bubble(
                side: .trailing,
                date: Self.moment,
                status: .failed,
                onRetry: { retried += 1 },
                onReply: { replied += 1 },
                content: {
                    PollCard(PollCardTests.question, options: PollCardTests.voted, total: 4, onVote: PollCardTests.vote)
                }
            )
            .frame(width: 360)
            .log(log.log)
        )
        await PageChecks.settle(drawn) { drawn.applied.contains(Self.group) }
        #expect(drawn.applied.contains(Self.group), "a group whose parts are read one at a time")
        #expect(!drawn.applied.contains(where: Self.isOneElement))
        let time = BubbleLook.timeAccessibility(offersRetry: true, offersReply: true, holdsControls: true)
        try drawn.performAction(named: "Try Again") { $0 == time }
        try drawn.performAction(named: "Reply") { $0 == time }
        #expect(retried == 1)
        #expect(replied == 1)
        #expect(log.written.contains(Written(.info, "retryTapped")))
        #expect(log.written.contains(Written(.info, "replied source=accessibilityAction")))
    }

    @Test("A voice message in a bubble keeps its player apart, so its seek is reached on its own")
    func voiceClipKeptApart() async throws {
        let position = HeldValue(Duration.seconds(2))
        let drawn = DrawnAccessibility(
            Bubble(side: .leading, date: Self.moment) {
                VoiceClipPlayer(
                    levels: [0.3, 0.9],
                    duration: .seconds(8),
                    state: .paused,
                    position: position.binding,
                    rate: .constant(1),
                    isPlayed: true,
                    onPlay: {},
                    onPause: {}
                )
            }
            .frame(width: 360)
        )
        await PageChecks.settle(drawn) { drawn.applied.contains(Self.group) }
        #expect(drawn.applied.contains(Self.group))
        #expect(!drawn.applied.contains(where: Self.isOneElement))
        try drawn.adjust(.increment)
        #expect(position.value > .seconds(2), "a swipe up seeks on")
    }

    @Test("A file still to download keeps its Download apart in a bubble; once it's on the device, one element again")
    func transferKeptApart() async {
        func message(_ transfer: TransferState) -> some View {
            Bubble(side: .leading, date: Self.moment) {
                FileCard(FileCardTests.name, detail: FileCardTests.detail, transfer: transfer) {}
            }
            .frame(width: 360)
        }
        let waiting = DrawnAccessibility(message(.notStarted(byteCount: 2_400_000)))
        await PageChecks.settle(waiting) { waiting.applied.contains(Self.group) }
        #expect(waiting.applied.contains(Self.group))
        let arrived = DrawnAccessibility(message(.complete))
        // The settle window: as long as the bubble above took to keep its parts apart, and more.
        await PageChecks.settle(arrived) { arrived.applied.contains(Self.group) }
        #expect(!arrived.applied.contains(Self.group))
        #expect(arrived.applied.contains(where: Self.isOneElement))
    }

    /// The swipe offered Reply by name on the bubble too, so a bubble read as a group, whose time offers Reply,
    /// offered it on two parts: VoiceOver never reached the group's, or the time listed Reply twice.
    @Test("A bubble that replies offers Reply once: on its time where it keeps controls apart, else on itself")
    func replyOfferedOnce() async {
        func offersReply(_ accessibility: ViewAccessibility) -> Bool {
            AccessibilityWords(accessibility).actionNames.contains("Reply")
        }
        let poll = DrawnAccessibility(
            Bubble(side: .trailing, date: Self.moment, onReply: {}, content: {
                PollCard(PollCardTests.question, options: PollCardTests.voted, total: 4, onVote: PollCardTests.vote)
            })
            .frame(width: 360)
        )
        await PageChecks.settle(poll) { poll.applied.contains(Self.group) }
        let time = BubbleLook.timeAccessibility(offersRetry: false, offersReply: true, holdsControls: true)
        #expect(poll.applied.filter(offersReply) == [time])
        let words = DrawnAccessibility(
            Bubble(side: .trailing, date: Self.moment, onReply: {}, content: {
                Text(verbatim: Self.words)
            })
            .frame(width: 360)
        )
        let replies = words.applied.filter(offersReply)
        #expect(replies.count == 1)
        #expect(replies.allSatisfy(Self.isOneElement), "on the bubble, read as one element")
    }

    /// The card said it held controls whatever it offered, so the person's own card, which offers none, made its
    /// bubble a group: the card and the time were separate stops, and Try Again and Reply moved to the time.
    @Test("A shared contact keeps Message and Add apart in a bubble; the person's own card, with none, is one element")
    func sharedContactKeptApartOnlyWithActions() async {
        func message(_ relation: SharedContactCard.Relation) -> some View {
            Bubble(side: .leading, date: Self.moment, onReply: {}, content: {
                SharedContactCard("Asha Rao", relation: relation, onOpen: {}, onAction: { _ in })
            })
            .frame(width: 360)
        }
        let stranger = DrawnAccessibility(message(.unknown))
        await PageChecks.settle(stranger) { stranger.applied.contains(Self.group) }
        #expect(stranger.applied.contains(Self.group), "Message and Add, each reached on its own")
        let own = DrawnAccessibility(message(.you))
        // The settle window: as long as the bubble above took to keep its parts apart, and more.
        await PageChecks.settle(own) { own.applied.contains(Self.group) }
        #expect(!own.applied.contains(Self.group))
        #expect(own.applied.contains(where: Self.isOneElement), "the card and the time, one stop")
    }

    @Test("Words in a bubble stay one element, and its time offers no actions of its own")
    func wordsStayOneElement() async {
        let drawn = DrawnAccessibility(
            Bubble(side: .trailing, date: Self.moment, status: .failed, onRetry: {}, onReply: {}, content: {
                Text(verbatim: Self.words)
            })
            .frame(width: 360)
        )
        await PageChecks.settle(drawn) { drawn.applied.contains(Self.group) }
        #expect(!drawn.applied.contains(Self.group))
        #expect(drawn.applied.contains(BubbleLook.accessibility(offersRetry: true, offersReply: true)))
        let time = BubbleLook.timeAccessibility(offersRetry: true, offersReply: true, holdsControls: true)
        #expect(!drawn.applied.contains(time), "the time offers nothing of its own")
    }

    @Test("Content with controls makes the bubble a group whose time offers its actions; else one element offers them")
    func readingByContent() {
        #expect(BubbleLook.accessibility(offersRetry: true, offersReply: true, holdsControls: true) == Self.group)
        #expect(BubbleLook.accessibility(offersRetry: false, holdsControls: true) == Self.group)
        let one = BubbleLook.accessibility(offersRetry: true, offersReply: true, holdsControls: false)
        #expect(one.element == .combined)
        #expect(one.sortPriority > 0, "read first in its row, before the Try Again button")
        #expect(AccessibilityWords(one).actionNames == ["Try Again", "Reply"])
        #expect(AccessibilityWords(BubbleLook.accessibility(offersRetry: true)).actionNames == ["Try Again"])
        #expect(BubbleLook.timeAccessibility(offersRetry: true, offersReply: true, holdsControls: false) == .init())
        let time = BubbleLook.timeAccessibility(offersRetry: true, offersReply: true, holdsControls: true)
        #expect(time.element == .asDrawn, "the time reads as the timestamp line has it")
        #expect(AccessibilityWords(time).actionNames == ["Try Again", "Reply"])
        let replies = BubbleLook.timeAccessibility(offersRetry: false, offersReply: true, holdsControls: true)
        #expect(AccessibilityWords(replies).actionNames == ["Reply"])
    }
}
