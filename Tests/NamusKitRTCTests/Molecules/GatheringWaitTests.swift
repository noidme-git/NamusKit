import Testing
@testable import NamusKitRTC

struct GatheringWaitTests {
    let stun = ICEServer(urls: ["stun:stun.example.com"])!
    let turn = ICEServer(urls: ["turn:turn.example.com"])!

    @Test("The servers decide what's waited for")
    func readsTheServers() {
        #expect(GatheringWait(iceServers: [], isPooled: false).servers == .none)
        #expect(GatheringWait(iceServers: [stun], isPooled: false).servers == .stun)
        #expect(GatheringWait(iceServers: [stun, turn], isPooled: false).servers == .relay)
    }

    @Test("With no candidates yet, a description waits until its cap")
    func waitsForHosts() {
        let wait = GatheringWait(iceServers: [stun], isPooled: false)
        #expect(wait.wait(elapsed: .milliseconds(300), quiet: .milliseconds(300), sinceDescription: .milliseconds(300))
            == .milliseconds(700))
    }

    @Test("Without servers, the device's own addresses and a quiet moment are enough")
    func directSettles() {
        var wait = GatheringWait(iceServers: [], isPooled: false)
        wait.add(.sample(Lines.hostIPv6))
        #expect(wait.hasWhatTheCallNeeds)
        #expect(wait.wait(elapsed: .milliseconds(50), quiet: .milliseconds(30), sinceDescription: .milliseconds(50))
            == .milliseconds(70))
        #expect(wait.wait(elapsed: .milliseconds(150), quiet: .milliseconds(100), sinceDescription: .milliseconds(150))
            == .zero)
    }

    @Test("With STUN, an IPv4 network waits for its public address; an IPv6-only one doesn't")
    func stunWaitsForAPublicAddressOnIPv4() {
        var ipv6Only = GatheringWait(iceServers: [stun], isPooled: false)
        ipv6Only.add(.sample(Lines.hostIPv6))
        #expect(ipv6Only.hasWhatTheCallNeeds)

        var ipv4 = GatheringWait(iceServers: [stun], isPooled: false)
        ipv4.add(.sample(Lines.hostIPv4))
        #expect(!ipv4.hasWhatTheCallNeeds)
        #expect(ipv4.wait(elapsed: .milliseconds(200), quiet: .milliseconds(150), sinceDescription: .milliseconds(200))
            == .milliseconds(800))
        ipv4.add(.sample(Lines.serverReflexive))
        #expect(ipv4.hasWhatTheCallNeeds)
    }

    @Test("Relay-only, where no own address comes, the first relay address is what the call needs, pooled or not")
    func relayOnlyWaitsForARelay() {
        var wait = GatheringWait(iceServers: [turn], isPooled: false, relaysOnly: true)
        #expect(!wait.hasWhatTheCallNeeds)
        wait.add(.sample(Lines.relay))
        #expect(wait.hasWhatTheCallNeeds)
        #expect(wait.wait(elapsed: .milliseconds(400), quiet: .milliseconds(100), sinceDescription: .milliseconds(400))
            == .zero)

        var pooled = GatheringWait(iceServers: [turn], isPooled: true, relaysOnly: true)
        pooled.add(.sample(Lines.relay))
        #expect(pooled.wait(elapsed: .milliseconds(400), quiet: .milliseconds(20), sinceDescription: .zero) == .zero)
    }

    @Test("With TURN, it waits for a relay address, up to two seconds")
    func relayWaits() {
        var wait = GatheringWait(iceServers: [stun, turn], isPooled: false)
        wait.add(.sample(Lines.hostIPv4))
        wait.add(.sample(Lines.serverReflexive))
        #expect(!wait.hasWhatTheCallNeeds)
        #expect(wait.wait(elapsed: .milliseconds(1500), quiet: .milliseconds(10), sinceDescription: .milliseconds(1500))
            == .milliseconds(500))
        #expect(wait.wait(elapsed: .seconds(2), quiet: .zero, sinceDescription: .seconds(2)) == .zero)
        wait.add(.sample(Lines.relay))
        #expect(wait.hasWhatTheCallNeeds)
    }

    @Test("A pooled connection waits only for its burst, settling faster, even past its cap")
    func pooledSettlesFast() {
        var wait = GatheringWait(iceServers: [stun], isPooled: true)
        #expect(wait.wait(elapsed: .seconds(5), quiet: .seconds(5), sinceDescription: .milliseconds(300))
            == .milliseconds(700))
        wait.add(.sample(Lines.hostIPv4))
        #expect(wait.wait(elapsed: .seconds(5), quiet: .milliseconds(5), sinceDescription: .milliseconds(10))
            == .milliseconds(15))
        #expect(wait.wait(elapsed: .seconds(5), quiet: .milliseconds(20), sinceDescription: .milliseconds(30)) == .zero)
    }
}
