import Foundation
import NamusKitIdentity
import Testing
@testable import NamusKitNotifications

/// The pass's format 1, checked against a test server written from it: what the kit seals opens there to the fields
/// it was made from, at the places the format gives them, and a pass that can't be made isn't.
@Suite("Push pass layout")
struct PushPassLayoutTests {
    let server = TestPushServer(keyIDs: [7])
    let layout = PushPassLayout(label: PushRelayConfiguration.Labels.example.pass)
    let installKey = SigningKey().verifyingKey

    func contents(voip: Data = Data(repeating: 0xB0, count: 32), alert: Data = Data(repeating: 0xA0, count: 32))
        -> PushPassLayout.Contents {
        PushPassLayout.Contents(
            classes: PushClasses(rawValue: 0x11),
            madeAt: 1_767_225_600,
            softEnd: 1_775_001_600,
            // swiftlint:disable:next force_unwrapping
            audience: PassAudience(bytes: Data(0..<8))!,
            installKey: installKey,
            voipToken: voip,
            alertToken: alert
        )
    }

    // MARK: Sealing

    @Test func theTestServerOpensAPassToTheFieldsItWasMadeFrom() throws {
        let opened = try server.openPass(layout.seal(contents(), to: server.serverKey(7)))

        #expect(opened.keyID == 7)
        #expect(opened.version == 1)
        #expect(opened.classes == 0x11)
        #expect(opened.madeAt == 1_767_225_600)
        #expect(opened.softEnd == 1_775_001_600)
        #expect(opened.audience == Data(0..<8))
        #expect(opened.installKey == installKey.rawRepresentation)
        #expect(opened.voipToken == Data(repeating: 0xB0, count: 32))
        #expect(opened.alertToken == Data(repeating: 0xA0, count: 32))
    }

    @Test func aSealedPassIsTheKeyIDThenTheEncapsulatedKeyAndCiphertext305BytesInAll() throws {
        let sealed = try layout.seal(contents(), to: server.serverKey(7))

        #expect(sealed.count == 305)
        #expect(sealed.first == 7)
        #expect(PushPassLayout.sealedByteCount == 305)
    }

    @Test func eachPassIsSealedAfresh() throws {
        let first = try layout.seal(contents(), to: server.serverKey(7))
        let second = try layout.seal(contents(), to: server.serverKey(7))

        #expect(first != second)
        #expect(try server.openPass(first).plaintext == server.openPass(second).plaintext)
    }

    @Test func aPassSealedUnderOneLabelDoesntOpenUnderAnother() throws {
        let sealed = try layout.seal(contents(), to: server.serverKey(7))

        #expect(throws: TestPushServer.Refusal.authentication) {
            try server.openPass(sealed, label: Data("other-push/v1/pass".utf8))
        }
    }

    // MARK: The 256 bytes

    @Test func theFieldsSitAtTheFormatsPlacesThenZeros() throws {
        let plaintext = [UInt8](try PushPassLayout.plaintext(of: contents(voip: Data([0xB1, 0xB2]), alert: Data())))

        #expect(plaintext.count == 256)
        #expect(plaintext[0...1] == [1, 0x11])
        #expect(plaintext[2..<10] == [0, 0, 0, 0, 0x69, 0x55, 0xB9, 0x00])
        #expect(plaintext[10..<18] == [0, 0, 0, 0, 0x69, 0xCC, 0x60, 0x00])
        #expect(Array(plaintext[18..<26]) == Array(0..<8))
        #expect(Data(plaintext[26..<58]) == installKey.rawRepresentation)
        #expect(plaintext[58...61] == [2, 0xB1, 0xB2, 0])
        #expect(plaintext[62...].allSatisfy { $0 == 0 })
    }

    @Test func twoLongestTokensUse252BytesAndLeaveFourZeros() throws {
        let plaintext = [UInt8](try PushPassLayout.plaintext(of: contents(
            voip: Data(repeating: 0xB0, count: 96),
            alert: Data(repeating: 0xA0, count: 96)
        )))

        #expect(plaintext.count == 256)
        #expect(plaintext[58] == 96)
        #expect(plaintext[155] == 96)
        #expect(plaintext[156..<252].allSatisfy { $0 == 0xA0 })
        #expect(plaintext[252...] == [0, 0, 0, 0])
    }

    @Test func aPassWithOneTokenCarriesTheOtherAsEmpty() throws {
        let opened = try server.openPass(layout.seal(contents(voip: Data()), to: server.serverKey(7)))

        #expect(opened.voipToken.isEmpty)
        #expect(opened.alertToken == Data(repeating: 0xA0, count: 32))
    }

    // MARK: Refusals

    @Test(arguments: [(97, 32), (32, 97), (255, 0)])
    func anOverlongTokenIsRefused(voip: Int, alert: Int) {
        let contents = contents(voip: Data(repeating: 0xB0, count: voip), alert: Data(repeating: 0xA0, count: alert))

        #expect(throws: PushPassLayout.LayoutError.tokenTooLong) {
            try layout.seal(contents, to: server.serverKey(7))
        }
    }

    @Test func aPassWithNoTokenIsRefused() {
        #expect(throws: PushPassLayout.LayoutError.noToken) {
            try layout.seal(contents(voip: Data(), alert: Data()), to: server.serverKey(7))
        }
    }
}
