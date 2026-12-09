import Testing
@testable import NamusKitRTC

struct SessionDescriptionTests {
    @Test("Its description names the kind and size, never the text")
    func describesWithoutTheText() {
        let description = SessionDescription(kind: .offer, sdp: SDP.voiceOffer)
        let text = String(describing: description)
        #expect(text == "SessionDescription(offer, \(SDP.voiceOffer.utf8.count) bytes)")
        #expect(!text.contains("opus"))
    }

    @Test("Only SDP within the size limit is taken from the other side")
    func checksWhatComesIn() {
        #expect(SessionDescription(kind: .offer, sdp: SDP.voiceOffer).isAcceptable)
        #expect(!SessionDescription(kind: .offer, sdp: "").isAcceptable)
        #expect(!SessionDescription(kind: .offer, sdp: "hello").isAcceptable)
        let atLimit = "v=" + String(repeating: "0", count: SessionDescription.maximumSize - 2)
        #expect(SessionDescription(kind: .answer, sdp: atLimit).isAcceptable)
        #expect(!SessionDescription(kind: .answer, sdp: atLimit + "0").isAcceptable)
    }
}
