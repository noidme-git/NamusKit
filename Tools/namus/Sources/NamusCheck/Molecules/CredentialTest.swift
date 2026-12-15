import Foundation

/// The credential test of spec 8.7.4, LooksLikeCredential: whether a piece of a string looks like a bearer token, a
/// PEM block, a JSON Web Token, a key with a well-known prefix, or a long run of high entropy. Characters are Unicode
/// scalar values, and each count counts them.
enum CredentialTest {
    /// The prefixes of well-known keys (step 3b).
    static let prefixes = [
        "sk_live_", "sk_test_", "rk_live_", "ghp_", "gho_", "ghs_", "ghu_", "github_pat_", "glpat-", "xoxb-", "xoxp-",
        "xoxa-", "AKIA", "ASIA", "AIza", "sk-"
    ].map { Array($0.unicodeScalars) }

    /// The characters of a run (step 3) other than letters and digits.
    private static let runMarks = Set("+/=_-.".unicodeScalars)

    /// LooksLikeCredential(s).
    static func looksLikeCredential(_ piece: String) -> Bool {
        let scalars = Array(piece.unicodeScalars)
        if holdsBearer(scalars) { return true }
        if holds(Array("-----BEGIN".unicodeScalars), in: scalars) || holds(Array("PRIVATE KEY".unicodeScalars),
                                                                          in: scalars) {
            return true
        }
        return runs(of: scalars).contains { run in
            isWebToken(run) || hasKnownPrefix(run) || isHighEntropy(run)
        }
    }

    /// Step 1: `bearer`, each letter in either case, then a space.
    private static func holdsBearer(_ scalars: [Unicode.Scalar]) -> Bool {
        let word = Array("bearer".unicodeScalars)
        guard scalars.count > word.count else { return false }
        return (0..<(scalars.count - word.count)).contains { start in
            scalars[start + word.count] == " " && word.indices.allSatisfy { index in
                lowered(scalars[start + index]) == word[index]
            }
        }
    }

    /// `scalar`, with an ASCII capital made small.
    private static func lowered(_ scalar: Unicode.Scalar) -> Unicode.Scalar {
        guard ("A"..."Z").contains(scalar), let small = Unicode.Scalar(scalar.value + 32) else { return scalar }
        return small
    }

    /// Whether `scalars` holds `needle`.
    private static func holds(_ needle: [Unicode.Scalar], in scalars: [Unicode.Scalar]) -> Bool {
        guard scalars.count >= needle.count else { return false }
        return (0...(scalars.count - needle.count)).contains { start in
            needle.indices.allSatisfy { scalars[start + $0] == needle[$0] }
        }
    }

    /// The runs of `scalars`: the longest sequences of ASCII letters, digits, `+`, `/`, `=`, `_`, `-` and `.`.
    private static func runs(of scalars: [Unicode.Scalar]) -> [ArraySlice<Unicode.Scalar>] {
        scalars.split { scalar in
            !(isLetter(scalar) || isDigit(scalar) || runMarks.contains(scalar))
        }
    }

    /// Step 3a: a JSON Web Token.
    private static func isWebToken(_ run: ArraySlice<Unicode.Scalar>) -> Bool {
        run.starts(with: "eyJ".unicodeScalars) && run.count > 30 && run.split(separator: ".").count == 3
    }

    /// Step 3b: a key with a well-known prefix.
    private static func hasKnownPrefix(_ run: ArraySlice<Unicode.Scalar>) -> Bool {
        run.count >= 16 && prefixes.contains { run.starts(with: $0) }
    }

    /// HighEntropy(r): at least 32 characters but `.`, with a capital, a small letter and a digit, at 4 bits a
    /// character or more, compared exactly.
    private static func isHighEntropy(_ run: ArraySlice<Unicode.Scalar>) -> Bool {
        let characters = run.filter { $0 != "." }
        guard characters.count >= 32, characters.contains(where: { ("A"..."Z").contains($0) }),
              characters.contains(where: { ("a"..."z").contains($0) }), characters.contains(where: isDigit)
        else { return false }
        var counts: [Unicode.Scalar: Int] = [:]
        for character in characters { counts[character, default: 0] += 1 }
        return entropyIsAtLeastFour(length: characters.count, counts: Array(counts.values))
    }

    /// Whether N^N ≥ 16^N × Π n(x)^n(x), for N `length` and the counts `counts`: the exponent of each prime on the
    /// left less that on the right. When every difference is 0 the two sides are equal; otherwise the sign of the
    /// difference of their logarithms decides, summed from the smallest prime up so the sum is the same each time.
    static func entropyIsAtLeastFour(length: Int, counts: [Int]) -> Bool {
        var difference: [Int: Int] = [2: -4 * length]
        for (prime, exponent) in factors(of: length) { difference[prime, default: 0] += exponent * length }
        for count in counts where count > 1 {
            for (prime, exponent) in factors(of: count) { difference[prime, default: 0] -= exponent * count }
        }
        let left = difference.filter { $0.value != 0 }.sorted { $0.key < $1.key }
        guard !left.isEmpty else { return true }
        return left.reduce(0.0) { $0 + Double($1.value) * log2(Double($1.key)) } > 0
    }

    /// The prime factors of `number`, each with its exponent.
    private static func factors(of number: Int) -> [(prime: Int, exponent: Int)] {
        var factors: [(prime: Int, exponent: Int)] = []
        var rest = number
        var prime = 2
        while prime * prime <= rest {
            var exponent = 0
            while rest % prime == 0 {
                rest /= prime
                exponent += 1
            }
            if exponent > 0 { factors.append((prime, exponent)) }
            prime += 1
        }
        if rest > 1 { factors.append((rest, 1)) }
        return factors
    }

    /// Whether `scalar` is an ASCII letter.
    private static func isLetter(_ scalar: Unicode.Scalar) -> Bool {
        ("A"..."Z").contains(scalar) || ("a"..."z").contains(scalar)
    }

    /// Whether `scalar` is an ASCII digit.
    private static func isDigit(_ scalar: Unicode.Scalar) -> Bool {
        ("0"..."9").contains(scalar)
    }
}
