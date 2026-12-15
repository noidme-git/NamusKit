import NamusKitLanguage

extension Vocabulary {
    /// The cases of `enumeration` in a project built against this vocabulary (spec 8.5.1): the language's own, then
    /// the roles the vocabulary adds to `SurfaceRole`, or the permissions its capabilities ask for that `Permission`
    /// doesn't hold. A permission is added only by a capability that asks for it (0.1 §13), so it can't be added
    /// alone. No other built-in enumeration takes an added case (G9).
    func cases(of enumeration: BuiltInEnumeration) -> [String] {
        let added: [String] = switch enumeration {
        case .surfaceRole: surfaceRoles
        case .permission: capabilities.compactMap(\.permission)
        default: []
        }
        var seen = Set(enumeration.cases)
        return enumeration.cases + added.filter { seen.insert($0).inserted }
    }
}

extension BuiltInEnumeration {
    /// The cases IR 0.1 carries of an enumeration a vocabulary may add cases to (spec 8.12), or nil for any other,
    /// all of whose cases it carries. A case a vocabulary adds that IR 0.1 does not carry is N0111 (8.5.1).
    ///
    /// `Permission`'s are those of the 0.1 format's own kit, so the two can never differ; `SurfaceRole`'s are the
    /// nine of the language with `outgoingBubble` and `incomingBubble`, as the 0.1 schema's `surfaceRole` lists them,
    /// which a test holds them to.
    var casesIRCarries: Set<String>? {
        switch self {
        case .surfaceRole: Set(cases + ["outgoingBubble", "incomingBubble"])
        case .permission: Set(SystemPermission.allCases.map(\.rawValue))
        default: nil
        }
    }
}
