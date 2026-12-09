import Foundation
import Testing

/// NamusKitWire writes no logs: it's pure value code, encoders and decoders and the values they read and write, which
/// docs/KITS.md keeps silent. The code that calls it logs what it does with the bytes and what a decoder throws.
///
/// So the kit's coverage is this list: every public type, each with the reason it doesn't log, checked against the
/// sources, so a new type, or a log, can't arrive without a decision. The kit's code ends at the molecules, so the
/// list sits with them.
struct LogCoverageTests {
    @Test("Every public type is listed as silent, with its reason")
    func everyPublicTypeIsAccountedFor() throws {
        #expect(try PublicTypes.declared(inKit: "NamusKitWire") == Set(LogCoverage.silentTypes.keys))
        for (type, reason) in LogCoverage.silentTypes {
            #expect(reason.isEmpty == false, "\(type) has no reason")
        }
    }

    @Test("The kit takes no log: none of its files import the kit that has one")
    func theKitTakesNoLog() throws {
        for (path, text) in try PublicTypes.sources(ofKit: "NamusKitWire") {
            #expect(text.contains("import NamusKitCore") == false, "\(path)")
        }
    }
}

/// What this kit's logging covers: nothing logs, and each public type says why.
enum LogCoverage {
    /// The public types, which don't log, and why.
    static let silentTypes: [String: String] = [
        "Base64URL": "Pure functions: base64url text to bytes and back.",
        "Hex": "Pure functions: hexadecimal text to bytes and back.",
        "Endianness": "A value.",
        "IntegerEncoding": "A value: how an integer is laid out in bytes.",
        "ExactWidthInteger": "A protocol marking the integer types with a fixed width.",
        "WireError": "A value: the error the decoders throw, which their callers log.",
        "ByteWriter": "An encoder into bytes in memory.",
        "ByteReader": "A decoder over bytes in memory: reading moves only its own offset.",
        "FrameFormat": "A value that encodes frames.",
        "FrameDecoder": "A decoder: it buffers bytes in memory and returns whole frames, or throws for its caller.",
        "TLVRecord": "A value.",
        "TLVFormat": "An encoder and decoder of TLV records.",
        "VersionedEnvelope": "A value: a decoded payload and its version.",
        "EnvelopeFormat": "An encoder and decoder of versioned envelopes.",
        "JSONValue": "A value: parsed JSON, which parses and encodes itself.",
        "CanonicalJSONEncoder": "An encoder."
    ]
}
