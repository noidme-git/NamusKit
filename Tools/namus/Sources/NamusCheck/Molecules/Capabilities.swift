import NamusSyntax

/// The capabilities of 0.1 §8 as a source uses them (spec 8.11.2, 8.12): the built-in four, and those the vocabulary
/// registers. The manifest's `needs` names each one a call uses; the built-in four, and a registered one whose
/// registration says so, run only from a person's own action.
enum Capabilities {
    /// The capabilities the renderer provides itself. A call of an endpoint with a `backend` runs `api.send`.
    static let builtIn: Set<String> = ["api.send", "link.open", "share.show", "permission.request"]

    /// The areas of 0.1's own actions, where nothing registers a capability: the effect areas of the language, and
    /// `api`, whose `api.send` an endpoint's call runs.
    private static let reservedAreas = BuiltInEffect.areas.union(["api"])

    /// The capability `run` uses, if any: `api.send` for an endpoint, a built-in one by its name, and a registered
    /// one, which is in no reserved area.
    static func used(by run: CallRun) -> String? {
        switch run {
        case .action:
            nil
        case .endpoint:
            "api.send"
        case .effect(let name):
            builtIn.contains(name) || !isReserved(name) ? name : nil
        }
    }

    /// Whether `name` is kept by the language, so that no capability has it (0.1 §8): `run`, or a name in a reserved
    /// area but the built-in four.
    static func isReserved(_ name: String) -> Bool {
        let area = name.split(separator: ".").first.map(String.init) ?? name
        return !builtIn.contains(name) && (name == "run" || reservedAreas.contains(area))
    }

    /// Whether the capability `name` runs only from a person's own action, as the built-in four always do.
    static func needsPersonsAction(_ name: String, in vocabulary: Vocabulary) -> Bool {
        builtIn.contains(name) || vocabulary.capabilities.contains { $0.name == name && $0.needsPersonsAction }
    }
}
