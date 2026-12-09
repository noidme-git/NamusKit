import Testing
@testable import NamusKitUI

/// The kit's built-in theme families, by name, so tests can run over each of them.
enum ThemeFamily: String, CaseIterable, Sendable, CustomTestStringConvertible {
    case glass
    case solid
    case elevated
    case outlined
    case immersive
    case highContrast

    /// The family in the system's colours.
    var theme: Theme {
        switch self {
        case .glass: .glass
        case .solid: .solid
        case .elevated: .elevated
        case .outlined: .outlined
        case .immersive: .immersive
        case .highContrast: .highContrast
        }
    }

    /// The family in `brand`'s colours and type.
    func theme(brand: Brand) -> Theme {
        switch self {
        case .glass: .glass(brand: brand)
        case .solid: .solid(brand: brand)
        case .elevated: .elevated(brand: brand)
        case .outlined: .outlined(brand: brand)
        case .immersive: .immersive(brand: brand)
        case .highContrast: .highContrast(brand: brand)
        }
    }

    var testDescription: String {
        rawValue
    }
}
