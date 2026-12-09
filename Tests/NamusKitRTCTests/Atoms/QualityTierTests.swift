import Testing
@testable import NamusKitRTC

struct QualityTierTests {
    @Test("The lowest tier is voice alone: 6 kbps in 120 ms packets, no adaptation, no video")
    func lowestTier() {
        let audio = QualityTier.lowest.audio
        #expect(audio.bitrate == 6_000)
        #expect(audio.packetTime == .milliseconds(120))
        #expect(audio.maximumPacketTime == .milliseconds(120))
        #expect(!audio.adaptsPacketTime)
        #expect(audio.usesInbandFEC)
        #expect(audio.usesDTX)
        #expect(!audio.sendsRedundantAudio)
        #expect(QualityTier.lowest.video == nil)
    }

    @Test("Every tier uses Opus's FEC and DTX, and none but the lowest packs more than 60 ms in a packet")
    func everyTierRepairsAndStaysQuiet() {
        for tier in QualityTier.allCases {
            #expect(tier.audio.usesInbandFEC)
            #expect(tier.audio.usesDTX)
            if tier != .lowest {
                #expect(tier.audio.maximumPacketTime == .milliseconds(60))
                #expect(tier.audio.adaptsPacketTime)
            }
        }
    }

    @Test("Tiers send more as they go up, and the voice tiers pause video")
    func tiersGrow() {
        let tiers = QualityTier.allCases
        for (lower, higher) in zip(tiers, tiers.dropFirst()) {
            #expect(lower < higher)
            #expect(lower.audio.bitrate <= higher.audio.bitrate)
            #expect((lower.video?.bitrate ?? 0) <= (higher.video?.bitrate ?? 0))
            #expect(lower.minimumBandwidth < higher.minimumBandwidth)
        }
        #expect(QualityTier.voiceOnly.video == nil)
        #expect(QualityTier.veryLow.video != nil)
    }

    @Test("Every picture is 16:9")
    func picturesKeepTheirShape() throws {
        for tier in QualityTier.allCases {
            guard let video = tier.video else { continue }
            #expect(video.width * 9 == video.height * 16)
        }
    }

    @Test("Deep redundancy is allowed only from the low tier down")
    func deepRedundancyAtLowTiers() {
        #expect(QualityTier.allCases.filter(\.allowsDeepRedundancy) == [.lowest, .voiceOnly, .veryLow, .low])
    }

    @Test("A link's bandwidth picks the highest tier it carries", arguments: [
        (0, QualityTier.lowest),
        (31_999, .lowest),
        (32_000, .voiceOnly),
        (99_999, .voiceOnly),
        (100_000, .veryLow),
        (200_000, .low),
        (699_999, .low),
        (700_000, .normal),
        (1_000_000, .high),
        (50_000_000, .high),
        (-1, .lowest)
    ])
    func picksTheTier(bitsPerSecond: Int, tier: QualityTier) {
        #expect(QualityTier.highest(fitting: bitsPerSecond) == tier)
    }
}
