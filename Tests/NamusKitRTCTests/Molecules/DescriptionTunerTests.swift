import Foundation
import Testing
@testable import NamusKitRTC

struct DescriptionTunerTests {
    let dred = CodecFeature(parameter: "x-example-dred", role: .lostPacketRecovery)!
    let enhance = CodecFeature(parameter: "x-example-enhance", role: .speechEnhancement)!

    func tuner(_ tier: QualityTier, features: Set<CodecFeature> = []) -> DescriptionTuner {
        DescriptionTuner(preferences: CodecPreferences(tier: tier, features: features))
    }

    func offer(_ sdp: String = SDP.voiceOffer) -> SessionDescription {
        SessionDescription(kind: .offer, sdp: sdp)
    }

    @Test("Opus gets DTX beside WebRTC's FEC, a 60 ms most, and keeps RED first at the normal tier")
    func normalTier() {
        let tuned = tuner(.normal).tunedLocal(offer()).sdp
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: tuned) == "a=fmtp:111 minptime=10;useinbandfec=1;usedtx=1")
        #expect(SDP.line(startingWith: "a=maxptime:", in: tuned) == "a=maxptime:60")
        #expect(SDP.line(startingWith: "a=ptime:", in: tuned) == nil)
        #expect(SDP.line(startingWith: "m=audio", in: tuned) == "m=audio 9 UDP/TLS/RTP/SAVPF 63 111 9 0 8")
        #expect(tuned.hasSuffix("\r\n"))
    }

    @Test("The lowest tier asks for 120 ms packets and lists Opus before RED")
    func lowestTier() {
        let tuned = tuner(.lowest).tunedLocal(offer()).sdp
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: tuned) == "a=fmtp:111 minptime=120;useinbandfec=1;usedtx=1")
        #expect(SDP.line(startingWith: "a=ptime:", in: tuned) == "a=ptime:120")
        #expect(SDP.line(startingWith: "a=maxptime:", in: tuned) == "a=maxptime:120")
        #expect(SDP.line(startingWith: "m=audio", in: tuned) == "m=audio 9 UDP/TLS/RTP/SAVPF 111 63 9 0 8")
    }

    @Test("Attributes are added inside the audio section, before a video section")
    func attributesStayInTheAudioSection() throws {
        let lines = SDP.lines(tuner(.low).tunedLocal(offer(SDP.videoOffer)).sdp)
        let video = try #require(lines.firstIndex { $0.hasPrefix("m=video") })
        let ptime = try #require(lines.firstIndex(of: "a=ptime:60"))
        let maxptime = try #require(lines.firstIndex(of: "a=maxptime:60"))
        #expect(ptime < video && maxptime < video)
        #expect(lines.filter { $0.hasPrefix("a=maxptime") }.count == 1)
    }

    @Test("A parameter already set is never changed, and none is added twice")
    func keepsWhatIsSet() {
        let sdp = SDP.voiceOffer.replacingOccurrences(of: "minptime=10;useinbandfec=1", with: "usedtx=0;useinbandfec=0")
        let once = tuner(.normal).tunedLocal(offer(sdp))
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: once.sdp) == "a=fmtp:111 usedtx=0;useinbandfec=0")
        #expect(tuner(.normal).tunedLocal(once) == once)
    }

    @Test("An Opus payload without a format line gets one after its rtpmap")
    func addsAMissingFormatLine() throws {
        let sdp = SDP.voiceOffer.replacingOccurrences(of: "a=fmtp:111 minptime=10;useinbandfec=1\r\n", with: "")
        let lines = SDP.lines(tuner(.normal).tunedLocal(offer(sdp)).sdp)
        let rtpmap = try #require(lines.firstIndex(of: "a=rtpmap:111 opus/48000/2"))
        #expect(lines[rtpmap + 1] == "a=fmtp:111 useinbandfec=1;usedtx=1")
    }

    @Test("minptime never goes over the most a packet may carry, and ptime is kept between the two")
    func packetTimesFit() {
        let sdp = SDP.voiceOffer
            .replacingOccurrences(of: "minptime=10", with: "minptime=100")
            .replacingOccurrences(of: "a=fmtp:111", with: "a=ptime:100\r\na=fmtp:111")
        let tuned = tuner(.low).tunedLocal(offer(sdp)).sdp
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: tuned)?.contains("minptime=60") == true)
        #expect(SDP.line(startingWith: "a=ptime:", in: tuned) == "a=ptime:60")
    }

    @Test("A remote maxptime lower than the tier's is kept, and ptime and minptime stay under it")
    func remoteMaximumIsNeverRaised() {
        let sdp = SDP.voiceOffer.replacingOccurrences(of: "a=fmtp:111", with: "a=maxptime:60\r\na=fmtp:111")
        let tuned = tuner(.lowest).tunedRemote(offer(sdp)).sdp
        #expect(SDP.line(startingWith: "a=maxptime:", in: tuned) == "a=maxptime:60")
        #expect(SDP.line(startingWith: "a=ptime:", in: tuned) == "a=ptime:60")
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: tuned)?.contains("minptime=60") == true)
        #expect(SDP.lines(tuned).filter { $0.hasPrefix("a=maxptime") }.count == 1)
    }

    @Test("A remote maxptime above the tier's comes down to it; one this device sets is the tier's")
    func remoteMaximumIsCapped() {
        let sdp = SDP.voiceOffer.replacingOccurrences(of: "a=fmtp:111", with: "a=maxptime:120\r\na=fmtp:111")
        let remote = tuner(.normal).tunedRemote(offer(sdp)).sdp
        #expect(SDP.line(startingWith: "a=maxptime:", in: remote) == "a=maxptime:60")
        let local = tuner(.lowest).tunedLocal(offer(sdp)).sdp
        #expect(SDP.line(startingWith: "a=maxptime:", in: local) == "a=maxptime:120")
    }

    @Test("Features go in this device's descriptions only, sorted, on every Opus payload")
    func featuresOnlyInOwnDescriptions() {
        let tuner = tuner(.lowest, features: [dred, enhance])
        let local = tuner.tunedLocal(offer()).sdp
        #expect(SDP.line(startingWith: "a=fmtp:111 ", in: local)
            == "a=fmtp:111 minptime=120;useinbandfec=1;usedtx=1;x-example-dred=1;x-example-enhance=1")
        let remote = tuner.tunedRemote(offer()).sdp
        #expect(!remote.contains("x-example"))
    }

    @Test("Only the features both sides said are negotiated")
    func negotiatesFeatures() {
        let ours = tuner(.lowest, features: [dred, enhance])
        let theirs = self.tuner(.normal, features: [dred]).tunedLocal(offer())
        #expect(ours.negotiatedFeatures(in: theirs) == [dred])
        #expect(ours.negotiatedFeatures(in: offer()).isEmpty)
        let older = tuner(.lowest).negotiatedFeatures(in: theirs)
        #expect(older.isEmpty)
    }

    @Test("The encoding for a peer follows its decoder: wideband and deep redundancy at the lowest tier")
    func encodingFollowsThePeer() {
        let ours = tuner(.lowest, features: [dred, enhance])
        let capable = self.tuner(.lowest, features: [dred, enhance]).tunedLocal(offer())
        let encoding = ours.audioEncoding(for: capable)
        #expect(encoding.prefersWideband)
        #expect(encoding.usesDeepRedundancy)
        #expect(!encoding.sendsRedundantAudio)
        let older = ours.audioEncoding(for: offer())
        #expect(!older.prefersWideband)
        #expect(!older.usesDeepRedundancy)
    }

    @Test("A description lists RED first, or Opus first, or has no RED")
    func readsTheRedOrder() {
        #expect(DescriptionTuner.listsRedundantAudioFirst(offer()))
        #expect(!DescriptionTuner.listsRedundantAudioFirst(tuner(.low).tunedLocal(offer())))
        let noRed = SDP.voiceOffer.replacingOccurrences(of: "63 111", with: "111")
            .replacingOccurrences(of: "a=rtpmap:63 red/48000/2\r\na=fmtp:63 111/111\r\n", with: "")
        #expect(!DescriptionTuner.listsRedundantAudioFirst(offer(noRed)))
        #expect(!DescriptionTuner.listsRedundantAudioFirst(offer("v=0\r\n")))
    }

    @Test("A description without audio, or with bare LF line ends, is handled")
    func otherShapes() {
        let noAudio = SessionDescription(kind: .offer, sdp: "v=0\r\ns=-\r\n")
        #expect(tuner(.lowest).tunedLocal(noAudio) == noAudio)
        let lineFeeds = SDP.voiceOffer.replacingOccurrences(of: "\r\n", with: "\n")
        let tuned = tuner(.normal).tunedLocal(offer(lineFeeds)).sdp
        #expect(!tuned.contains("\r\n"))
        #expect(tuned.contains("a=fmtp:111 minptime=10;useinbandfec=1;usedtx=1\n"))
    }
}
