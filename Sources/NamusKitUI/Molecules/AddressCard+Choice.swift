extension AddressCardLook {
    /// Whether people choose a card among others, whether they can now, and whether it's the one chosen.
    enum Choice: Equatable {
        /// People don't choose it: it's never drawn or heard as selected.
        case notChosen
        /// People choose it, and can now: a button, selected or not.
        case available(isSelected: Bool)
        /// People would choose it, but it can't be used here: dimmed, heard as "Unavailable", selected or not.
        case unavailable(isSelected: Bool)

        /// The choice of a card that people choose where `isSelectable`, that can be used here where `isAvailable`,
        /// and that the app marks as chosen where `isSelected`.
        init(isSelectable: Bool, isAvailable: Bool, isSelected: Bool) {
            if !isSelectable {
                self = .notChosen
            } else if isAvailable {
                self = .available(isSelected: isSelected)
            } else {
                self = .unavailable(isSelected: isSelected)
            }
        }

        /// Whether the card is drawn and heard as the one chosen.
        var isSelected: Bool {
            switch self {
            case .notChosen: false
            case .available(let isSelected), .unavailable(let isSelected): isSelected
            }
        }
    }
}
