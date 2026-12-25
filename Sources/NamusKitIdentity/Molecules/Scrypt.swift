import CryptoKit
import Foundation

/// scrypt (RFC 7914): a key from a passphrase and a salt, at a cost in memory and time that makes guessing slow.
///
/// It stretches the passphrase with PBKDF2-HMAC-SHA256 into one block of 128 × `blockSize` bytes for each of
/// `parallelism` lanes, mixes each lane through 2^`logN` blocks of memory with the Salsa20/8 core, and stretches the
/// result into the key with PBKDF2 again. The memory is 128 × `blockSize` × 2^`logN` bytes: 64 MiB at the defaults
/// and `logN` 16. It's allocated only after the parameters are checked, and wiped before it's freed.
///
/// The work is synchronous: callers run it off their actor. It asks `isCancelled` once before it takes any memory,
/// then before every round of each lane's two loops, and throws ``IdentityError/cancelled`` at the first that says yes,
/// so a derivation cancelled before it starts takes no memory at all.
package enum Scrypt {
    /// The key for `passphrase` and `salt` at cost `logN` (N = 2^`logN`).
    ///
    /// - Parameters:
    ///   - passphrase: The passphrase's bytes, as the caller encodes them.
    ///   - salt: The salt, at random for each key.
    ///   - logN: The cost in memory and time, from 1; each step doubles both.
    ///   - blockSize: RFC 7914's r, 8 by default.
    ///   - parallelism: RFC 7914's p, 1 by default.
    ///   - byteCount: How long a key to derive, 32 bytes by default.
    ///   - isCancelled: Whether to stop, asked before the memory is taken and before every round; the current task's
    ///     cancellation by default.
    /// - Throws: ``IdentityError/cancelled`` once `isCancelled` says yes.
    package static func deriveKey(
        from passphrase: some DataProtocol,
        salt: some DataProtocol,
        logN: UInt8,
        blockSize: Int = 8,
        parallelism: Int = 1,
        byteCount: Int = 32,
        isCancelled: () -> Bool = { Task.isCancelled }
    ) throws(IdentityError) -> Data {
        // Integerify reads one word, so N stays below 2^32; r × p stays below 2^30, as RFC 7914 requires.
        precondition((1 ..< 32).contains(logN), "scrypt's logN runs from 1 to 31")
        precondition(blockSize >= 1 && parallelism >= 1, "scrypt's r and p are at least 1")
        let (blocks, blocksOverflow) = blockSize.multipliedReportingOverflow(by: parallelism)
        precondition(!blocksOverflow && blocks < 1 << 30, "scrypt's r × p is below 2^30")
        precondition(byteCount >= 1, "scrypt derives at least one byte")
        let rounds = 1 << Int(logN)
        let laneWords = 32 * blockSize
        let lanesWords = 32 * blocks
        let scratchWords = 2 * laneWords + 16
        let (memoryWords, memoryOverflow) = rounds.multipliedReportingOverflow(by: laneWords)
        precondition(!memoryOverflow, "scrypt's memory fits in an Int")
        guard !isCancelled() else { throw .cancelled }

        let key = SymmetricKey(data: Data(passphrase))
        // The lanes, the 2^logN blocks of memory, and room to mix one lane in, all wiped before they're freed.
        let lanes = UnsafeMutablePointer<UInt32>.allocate(capacity: lanesWords)
        let memory = UnsafeMutablePointer<UInt32>.allocate(capacity: memoryWords)
        let scratch = UnsafeMutablePointer<UInt32>.allocate(capacity: scratchWords)
        defer {
            for (words, count) in [(lanes, lanesWords), (memory, memoryWords), (scratch, scratchWords)] {
                wipe(words, count: count)
                words.deallocate()
            }
        }

        var stretched = pbkdf2(key: key, salt: salt, byteCount: 4 * lanesWords)
        load(stretched, into: lanes)
        wipe(&stretched)
        for lane in 0 ..< parallelism {
            try mix(lanes + lane * laneWords, rounds: rounds, blockSize: blockSize, memory: memory, scratch: scratch,
                    isCancelled: isCancelled)
        }
        var mixed = bytes(lanes, count: lanesWords)
        var derived = pbkdf2(key: key, salt: mixed, byteCount: byteCount)
        defer { wipe(&derived) }
        wipe(&mixed)
        return Data(derived)
    }

    // MARK: ROMix and BlockMix

    /// RFC 7914's scryptROMix on the `32 × blockSize` words at `lane`, in place: `rounds` blocks written to `memory`,
    /// then `rounds` read back from it at places the lane chooses. `scratch` holds two lanes and 16 more words.
    private static func mix( // swiftlint:disable:this function_parameter_count - the lane, N, r, buffers and stop
        _ lane: UnsafeMutablePointer<UInt32>,
        rounds: Int,
        blockSize: Int,
        memory: UnsafeMutablePointer<UInt32>,
        scratch: UnsafeMutablePointer<UInt32>,
        isCancelled: () -> Bool
    ) throws(IdentityError) {
        let laneWords = 32 * blockSize
        var current = scratch
        var next = scratch + laneWords
        let block = scratch + 2 * laneWords
        current.update(from: lane, count: laneWords)
        for round in 0 ..< rounds {
            guard !isCancelled() else { throw .cancelled }
            (memory + round * laneWords).update(from: current, count: laneWords)
            blockMix(current, into: next, blockSize: blockSize, block: block)
            swap(&current, &next)
        }
        // Integerify: the first word of the last block, modulo N.
        let lastBlock = (2 * blockSize - 1) * 16
        let mask = UInt32(truncatingIfNeeded: rounds - 1)
        for _ in 0 ..< rounds {
            guard !isCancelled() else { throw .cancelled }
            let chosen = memory + Int(current[lastBlock] & mask) * laneWords
            for index in 0 ..< laneWords {
                current[index] ^= chosen[index]
            }
            blockMix(current, into: next, blockSize: blockSize, block: block)
            swap(&current, &next)
        }
        lane.update(from: current, count: laneWords)
    }

    /// RFC 7914's scryptBlockMix of the `2 × blockSize` blocks at `input` into `output`: each block is the Salsa20/8
    /// core of the one before it combined with the next input, the even ones first and then the odd ones. `block`
    /// holds the 16 words being mixed.
    private static func blockMix(
        _ input: UnsafeMutablePointer<UInt32>,
        into output: UnsafeMutablePointer<UInt32>,
        blockSize: Int,
        block: UnsafeMutablePointer<UInt32>
    ) {
        block.update(from: input + (2 * blockSize - 1) * 16, count: 16)
        for index in 0 ..< 2 * blockSize {
            let source = input + index * 16
            for word in 0 ..< 16 {
                block[word] ^= source[word]
            }
            salsa20Core(block)
            let place = index.isMultiple(of: 2) ? index / 2 : blockSize + index / 2
            (output + place * 16).update(from: block, count: 16)
        }
    }

    // MARK: Salsa20/8

    /// The Salsa20/8 core (RFC 7914, section 3) on the 16 words at `block`, in place: four double rounds, then the
    /// input added back.
    private static func salsa20Core(_ block: UnsafeMutablePointer<UInt32>) {
        // The 16 words, named by their place, as the RFC's code names them.
        var x00 = block[0], x01 = block[1], x02 = block[2], x03 = block[3]
        var x04 = block[4], x05 = block[5], x06 = block[6], x07 = block[7]
        var x08 = block[8], x09 = block[9], x10 = block[10], x11 = block[11]
        var x12 = block[12], x13 = block[13], x14 = block[14], x15 = block[15]
        for _ in 0 ..< 4 {
            // Columns,
            quarterRound(&x00, &x04, &x08, &x12)
            quarterRound(&x05, &x09, &x13, &x01)
            quarterRound(&x10, &x14, &x02, &x06)
            quarterRound(&x15, &x03, &x07, &x11)
            // then rows.
            quarterRound(&x00, &x01, &x02, &x03)
            quarterRound(&x05, &x06, &x07, &x04)
            quarterRound(&x10, &x11, &x08, &x09)
            quarterRound(&x15, &x12, &x13, &x14)
        }
        block[0] &+= x00; block[1] &+= x01; block[2] &+= x02; block[3] &+= x03
        block[4] &+= x04; block[5] &+= x05; block[6] &+= x06; block[7] &+= x07
        block[8] &+= x08; block[9] &+= x09; block[10] &+= x10; block[11] &+= x11
        block[12] &+= x12; block[13] &+= x13; block[14] &+= x14; block[15] &+= x15
    }

    /// Salsa20's quarter round on four words, the first of which leads.
    private static func quarterRound(
        _ first: inout UInt32,
        _ second: inout UInt32,
        _ third: inout UInt32,
        _ fourth: inout UInt32
    ) {
        second ^= rotated(first &+ fourth, by: 7)
        third ^= rotated(second &+ first, by: 9)
        fourth ^= rotated(third &+ second, by: 13)
        first ^= rotated(fourth &+ third, by: 18)
    }

    private static func rotated(_ word: UInt32, by count: UInt32) -> UInt32 {
        (word &<< count) | (word &>> (32 &- count))
    }

    // MARK: PBKDF2 and bytes

    /// PBKDF2-HMAC-SHA256 with one iteration, as scrypt uses it: HMAC of the salt and each block's number, in turn.
    private static func pbkdf2(key: SymmetricKey, salt: some DataProtocol, byteCount: Int) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(byteCount + SHA256.byteCount)
        var blockNumber: UInt32 = 1
        while output.count < byteCount {
            var code = HMAC<SHA256>(key: key)
            code.update(data: salt)
            code.update(data: withUnsafeBytes(of: blockNumber.bigEndian) { Array($0) })
            output.append(contentsOf: code.finalize())
            blockNumber += 1
        }
        let derived = Array(output.prefix(byteCount))
        wipe(&output)
        return derived
    }

    /// `bytes`, whose count is a multiple of four, as little-endian words at `words`.
    private static func load(_ bytes: [UInt8], into words: UnsafeMutablePointer<UInt32>) {
        for index in 0 ..< bytes.count / 4 {
            let start = 4 * index
            words[index] = UInt32(bytes[start]) | UInt32(bytes[start + 1]) << 8 | UInt32(bytes[start + 2]) << 16
                | UInt32(bytes[start + 3]) << 24
        }
    }

    /// The `count` words at `words` as little-endian bytes.
    private static func bytes(_ words: UnsafeMutablePointer<UInt32>, count: Int) -> [UInt8] {
        (0 ..< 4 * count).map { UInt8(truncatingIfNeeded: words[$0 / 4] >> (8 * UInt32($0 % 4))) }
    }

    // MARK: Wiping

    /// Zeros `count` words at `words` with `memset_s`, which the compiler may not leave out.
    private static func wipe(_ words: UnsafeMutablePointer<UInt32>, count: Int) {
        let byteCount = count * MemoryLayout<UInt32>.stride
        _ = memset_s(words, byteCount, 0, byteCount)
    }

    private static func wipe<Element: FixedWidthInteger>(_ array: inout [Element]) {
        array.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return }
            _ = memset_s(base, buffer.count, 0, buffer.count)
        }
    }
}
