import Foundation
@testable import NamusKitNostr
import Testing

/// Messages of a type this kit doesn't read, such as a relay's own reports: passed on to the app, in order, on
/// ``Relay/otherFrames``, which keeps the newest when nobody reads them.
@Suite(.timeLimit(.minutes(1)))
struct OtherFramesTests {
    @Test func aMessageOfATypeTheKitDoesntReadArrivesOnOtherFrames() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let report = #"["REPORT",{"status":"ok"}]"#
        socket.deliver(.text(report))

        var frames = harness.relay.otherFrames.makeAsyncIterator()
        #expect(await frames.next() == OtherFrame(type: "REPORT", json: Data(report.utf8)))
    }

    @Test func otherFramesKeepTheNewestWhenNobodyReadsThem() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        let capacity = Relay.otherFrameQueueCapacity
        for index in 0...capacity {
            socket.deliver(.text(#"["REPORT",\#(index)]"#))
        }
        // Messages are read in order, so once the notice comes, every report before it has been passed on.
        socket.deliver(.notice("after the reports"))
        var notices = harness.relay.notices.makeAsyncIterator()
        #expect(await notices.next() == "after the reports")

        var frames = harness.relay.otherFrames.makeAsyncIterator()
        #expect(await frames.next() == OtherFrame(type: "REPORT", json: Data(#"["REPORT",1]"#.utf8)))
    }

    @Test func aMessageThatIsntOneIsntPassedOn() async throws {
        let harness = RelayHarness()
        let socket = try await harness.open()
        socket.deliver(.text(#"{"not":"a message"}"#))
        socket.deliver(.text(#"["REPORT"]"#))

        var frames = harness.relay.otherFrames.makeAsyncIterator()
        #expect(await frames.next() == OtherFrame(type: "REPORT", json: Data(#"["REPORT"]"#.utf8)))
    }
}
