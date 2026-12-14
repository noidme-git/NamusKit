/// Reads Unicode scalars from UTF-8 bytes as RFC 3629 defines it, and tells well-formed sequences from ill-formed
/// ones: no overlong form, no surrogate, nothing above U+10FFFF.
enum UTF8Decoding {
    /// One step through the bytes.
    struct Step: Equatable {
        /// The scalar's value, or nil when the bytes are not well-formed UTF-8.
        let scalar: UInt32?
        /// How many bytes the step takes: the scalar's length, or, for ill-formed bytes, the maximal subpart of a
        /// well-formed sequence (Unicode 16.0.0, section 3.9), which is at least one byte.
        let length: Int
    }

    /// The step at `offset`, which is inside `bytes`.
    static func step(in bytes: [UInt8], at offset: Int) -> Step {
        let lead = bytes[offset]
        if lead < 0x80 { return Step(scalar: UInt32(lead), length: 1) }
        let length: Int
        var lowest: UInt8 = 0x80
        var highest: UInt8 = 0xBF
        switch lead {
        case 0xC2...0xDF: length = 2
        case 0xE0: length = 3; lowest = 0xA0
        case 0xE1...0xEC, 0xEE...0xEF: length = 3
        case 0xED: length = 3; highest = 0x9F
        case 0xF0: length = 4; lowest = 0x90
        case 0xF1...0xF3: length = 4
        case 0xF4: length = 4; highest = 0x8F
        default: return Step(scalar: nil, length: 1)
        }
        var value = UInt32(lead) & (length == 2 ? 0x1F : length == 3 ? 0x0F : 0x07)
        var next = offset + 1
        while next < offset + length {
            guard next < bytes.count, (lowest...highest).contains(bytes[next]) else {
                return Step(scalar: nil, length: next - offset)
            }
            value = value << 6 | UInt32(bytes[next] & 0x3F)
            lowest = 0x80
            highest = 0xBF
            next += 1
        }
        return Step(scalar: value, length: length)
    }

    /// The offset of the first byte of the first ill-formed sequence in `bytes`, or nil when they're all UTF-8.
    static func firstIllFormedOffset(in bytes: [UInt8]) -> Int? {
        var offset = 0
        while offset < bytes.count {
            let step = step(in: bytes, at: offset)
            if step.scalar == nil { return offset }
            offset += step.length
        }
        return nil
    }
}
