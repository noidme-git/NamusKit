import Foundation
import Testing
@testable import NamusKitWire

struct VersionedEnvelopeTests {
    private enum NoteVersion: UInt8 {
        case first = 1
        case second = 2
    }

    private enum WideVersion: UInt16 {
        case large = 300
    }

    private enum SignedVersion: Int8 {
        case negative = -1
    }

    @Test func writesTheVersionThenThePayload() throws {
        let format = EnvelopeFormat<NoteVersion>()
        #expect(try format.encode(Data([0xAA, 0xBB]), version: .second) == Data([0x02, 0xAA, 0xBB]))
        let fixed = EnvelopeFormat<NoteVersion>(versionEncoding: .uint16)
        #expect(try fixed.encode(Data([0xAA]), version: .first) == Data([0x00, 0x01, 0xAA]))
    }

    @Test(arguments: [IntegerEncoding.leb128, .uint8, .uint32(.littleEndian)])
    func roundTripsKnownVersions(encoding: IntegerEncoding) throws {
        let format = EnvelopeFormat<NoteVersion>(versionEncoding: encoding)
        var generator = SeededGenerator(seed: 0xE4E)
        for index in 0..<100 {
            let payload = generator.bytes(upTo: 64)
            let version: NoteVersion = index.isMultiple(of: 2) ? .first : .second
            #expect(try format.decode(format.encode(payload, version: version)) == .known(version, payload: payload))
        }
    }

    /// A newer writer's version is reported with its payload, not misread and not a crash.
    @Test func reportsAnUnknownVersion() throws {
        let format = EnvelopeFormat<NoteVersion>()
        #expect(try format.decode(Data([0x07, 0xAA])) == .unknown(version: 7, payload: Data([0xAA])))
        #expect(try format.decode(Data([0x00])) == .unknown(version: 0, payload: Data()))
    }

    @Test func reportsAVersionBeyondTheRawType() throws {
        let format = EnvelopeFormat<NoteVersion>()
        #expect(try format.decode(Data([0xAC, 0x02, 0xAA])) == .unknown(version: 300, payload: Data([0xAA])))
    }

    @Test func refusesBytesWithoutAWholeVersion() {
        #expect(throws: WireError.truncated) { try EnvelopeFormat<NoteVersion>().decode(Data()) }
        #expect(throws: WireError.truncated) { try EnvelopeFormat<NoteVersion>().decode(Data([0x80])) }
        let fixed = EnvelopeFormat<NoteVersion>(versionEncoding: .uint32)
        #expect(throws: WireError.truncated) { try fixed.decode(Data([0x00, 0x00, 0x01])) }
    }

    @Test func refusesAVersionItsFieldCantHold() {
        let format = EnvelopeFormat<WideVersion>(versionEncoding: .uint8)
        #expect(throws: WireError.valueOutOfRange) { try format.encode(Data(), version: .large) }
        let signed = EnvelopeFormat<SignedVersion>()
        #expect(throws: WireError.valueOutOfRange) { try signed.encode(Data(), version: .negative) }
    }
}
