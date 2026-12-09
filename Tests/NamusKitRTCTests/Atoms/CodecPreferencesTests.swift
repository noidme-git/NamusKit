import Testing
@testable import NamusKitRTC

struct CodecPreferencesTests {
    let enhancement = CodecFeature(parameter: "x-example-enhance", role: .speechEnhancement)!
    let recovery = CodecFeature(parameter: "x-example-recover", role: .lostPacketRecovery)!

    @Test("A feature's parameter starts with x- and holds lower-case letters, digits and hyphens", arguments: [
        ("x-example-dred", true),
        ("x-a1", true),
        ("x-", false),
        ("example-dred", false),
        ("x-Example", false),
        ("x-example_dred", false),
        ("x-example=1", false),
        ("x-example;usedtx", false),
        ("x-" + String(repeating: "a", count: 62), true),
        ("x-" + String(repeating: "a", count: 63), false)
    ])
    func validatesTheParameter(parameter: String, isValid: Bool) {
        #expect((CodecFeature(parameter: parameter) != nil) == isValid)
    }

    @Test("At the lowest tier, voice goes wideband only when the other side's decoder enhances speech")
    func widebandNeedsEnhancement() {
        let preferences = CodecPreferences(tier: .lowest, features: [enhancement])
        let negotiated = preferences.audioEncoding(negotiatedFeatures: [enhancement], peerTakesRedundantAudio: false)
        #expect(negotiated.prefersWideband)
        #expect(!preferences.audioEncoding(negotiatedFeatures: [], peerTakesRedundantAudio: false).prefersWideband)
        let normal = CodecPreferences(tier: .normal, features: [enhancement])
        #expect(!normal.audioEncoding(negotiatedFeatures: [enhancement], peerTakesRedundantAudio: true).prefersWideband)
    }

    @Test("Deep redundancy goes only at low tiers, to a decoder that rebuilds lost packets")
    func deepRedundancyNeedsRecoveryAndALowTier() {
        for tier in QualityTier.allCases {
            let preferences = CodecPreferences(tier: tier, features: [recovery])
            let withPeer = preferences.audioEncoding(negotiatedFeatures: [recovery], peerTakesRedundantAudio: false)
            let withoutPeer = preferences.audioEncoding(negotiatedFeatures: [], peerTakesRedundantAudio: false)
            #expect(withPeer.usesDeepRedundancy == tier.allowsDeepRedundancy)
            #expect(!withoutPeer.usesDeepRedundancy)
        }
    }

    @Test("Redundant audio goes only to a side that asks for it, at a tier that sends it")
    func redundantAudioNeedsThePeer() {
        let normal = CodecPreferences(tier: .normal)
        #expect(normal.audioEncoding(negotiatedFeatures: [], peerTakesRedundantAudio: true).sendsRedundantAudio)
        #expect(!normal.audioEncoding(negotiatedFeatures: [], peerTakesRedundantAudio: false).sendsRedundantAudio)
        let low = CodecPreferences(tier: .low)
        #expect(!low.audioEncoding(negotiatedFeatures: [], peerTakesRedundantAudio: true).sendsRedundantAudio)
    }
}
