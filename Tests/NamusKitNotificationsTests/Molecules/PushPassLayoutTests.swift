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
            holder: .person(voipToken: voip),
            alertToken: alert
        )
    }

    /// A public pass's contents: bound to 32 bytes of 0xC0, for the app `appID`, with `alert`.
    func publicContents(appID: Data = Data("example".utf8), alert: Data = Data(repeating: 0xA0, count: 32))
        -> PushPassLayout.Contents {
        var contents = contents(alert: alert)
        contents.classes = PushClasses(rawValue: 0x10)
        contents.holder = .anyone(boundKey: Data(repeating: 0xC0, count: 32), appID: appID)
        return contents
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
        #expect(opened.boundKey == nil)
        #expect(opened.appID == nil)
    }

    // MARK: A public pass

    @Test func aPublicPassCarriesTheFlagTheBoundKeyAndTheAppsIDWhereThePersonsVoIPTokenGoes() throws {
        let plaintext = [UInt8](try PushPassLayout.plaintext(of: publicContents(alert: Data([0xA1, 0xA2]))))

        #expect(plaintext.count == 256)
        #expect(plaintext[0...1] == [1, 0x10])
        #expect(plaintext[2..<10] == [0, 0, 0, 0, 0x69, 0x55, 0xB9, 0x00])
        #expect(plaintext[10..<18] == [0, 0, 0, 0, 0x69, 0xCC, 0x60, 0x00])
        #expect(Array(plaintext[18..<26]) == Array(0..<8))
        #expect(Data(plaintext[26..<58]) == installKey.rawRepresentation)
        #expect(plaintext[58] == 0xFF)
        #expect(plaintext[59..<91].allSatisfy { $0 == 0xC0 })
        #expect(Array(plaintext[91..<98]) == Array("example".utf8))
        #expect(plaintext[98..<155].allSatisfy { $0 == 0 })
        #expect(plaintext[155...157] == [2, 0xA1, 0xA2])
        #expect(plaintext[158...].allSatisfy { $0 == 0 })
    }

    @Test func aPublicPassWithTheLongestAppIDAndAlertTokenUses252BytesAndLeavesFourZeros() throws {
        let appID = Data(repeating: UInt8(ascii: "x"), count: 64)
        let plaintext = [UInt8](try PushPassLayout.plaintext(of: publicContents(
            appID: appID,
            alert: Data(repeating: 0xA0, count: 96)
        )))

        #expect(plaintext.count == 256)
        #expect(plaintext[58] == 0xFF)
        #expect(Data(plaintext[91..<155]) == appID)
        #expect(plaintext[155] == 96)
        #expect(plaintext[156..<252].allSatisfy { $0 == 0xA0 })
        #expect(plaintext[252...] == [0, 0, 0, 0])
    }

    @Test func theTestServerOpensAPublicPassToItsBoundKeyAppIDAndAlertToken() throws {
        let opened = try server.openPass(layout.seal(publicContents(), to: server.serverKey(7)))

        #expect(opened.classes == 0x10)
        #expect(opened.audience == Data(0..<8))
        #expect(opened.installKey == installKey.rawRepresentation)
        #expect(opened.boundKey == Data(repeating: 0xC0, count: 32))
        #expect(opened.appID == Data("example".utf8))
        #expect(opened.voipToken.isEmpty)
        #expect(opened.alertToken == Data(repeating: 0xA0, count: 32))
    }

    @Test func aPublicPassNeedsTheAlertTokenAsStrangersNeverRing() {
        #expect(throws: PushPassLayout.LayoutError.noToken) {
            try layout.seal(publicContents(alert: Data()), to: server.serverKey(7))
        }
        #expect(throws: PushPassLayout.LayoutError.tokenTooLong) {
            try layout.seal(publicContents(alert: Data(repeating: 0xA0, count: 97)), to: server.serverKey(7))
        }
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
