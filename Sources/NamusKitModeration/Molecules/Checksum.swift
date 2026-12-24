extension TextScreen {
    /// The check a number's last digit makes on the digits before it, so a checked-number detector finds an identity
    /// or a card number and not any number of its length.
    public enum Checksum: String, Sendable, Hashable, CaseIterable {
        /// Verhoeff's dihedral check, which catches every error in one digit and every swap of two neighbours, as
        /// some identity numbers use.
        case verhoeff
        /// Luhn's check, as payment card numbers use.
        case luhn

        /// Whether `digits`, each from 0 to 9 and the check digit last, pass the check.
        func validates(_ digits: [Int]) -> Bool {
            switch self {
            case .verhoeff: Self.passesVerhoeff(digits)
            case .luhn: Self.passesLuhn(digits)
            }
        }

        private static func passesLuhn(_ digits: [Int]) -> Bool {
            var sum = 0
            for (position, digit) in digits.reversed().enumerated() {
                let doubled = position.isMultiple(of: 2) ? digit : digit * 2
                sum += doubled > 9 ? doubled - 9 : doubled
            }
            return sum.isMultiple(of: 10)
        }

        private static func passesVerhoeff(_ digits: [Int]) -> Bool {
            var check = 0
            for (position, digit) in digits.reversed().enumerated() {
                check = verhoeffProducts[check][verhoeffPermutations[position % 8][digit]]
            }
            return check == 0
        }

        /// The multiplication table of the dihedral group D5.
        private static let verhoeffProducts: [[Int]] = [
            [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
            [1, 2, 3, 4, 0, 6, 7, 8, 9, 5],
            [2, 3, 4, 0, 1, 7, 8, 9, 5, 6],
            [3, 4, 0, 1, 2, 8, 9, 5, 6, 7],
            [4, 0, 1, 2, 3, 9, 5, 6, 7, 8],
            [5, 9, 8, 7, 6, 0, 4, 3, 2, 1],
            [6, 5, 9, 8, 7, 1, 0, 4, 3, 2],
            [7, 6, 5, 9, 8, 2, 1, 0, 4, 3],
            [8, 7, 6, 5, 9, 3, 2, 1, 0, 4],
            [9, 8, 7, 6, 5, 4, 3, 2, 1, 0]
        ]

        /// The permutation applied to a digit at each position from the right, repeating every eight: the one at
        /// position k is the one at position 1 applied k times.
        private static let verhoeffPermutations: [[Int]] = [
            [0, 1, 2, 3, 4, 5, 6, 7, 8, 9],
            [1, 5, 7, 6, 2, 8, 3, 0, 9, 4],
            [5, 8, 0, 3, 7, 9, 6, 1, 4, 2],
            [8, 9, 1, 6, 0, 4, 3, 5, 2, 7],
            [9, 4, 5, 3, 1, 2, 6, 8, 7, 0],
            [4, 2, 8, 6, 5, 7, 3, 9, 0, 1],
            [2, 7, 9, 3, 8, 0, 6, 4, 1, 5],
            [7, 0, 4, 6, 9, 1, 3, 2, 5, 8]
        ]
    }
}
