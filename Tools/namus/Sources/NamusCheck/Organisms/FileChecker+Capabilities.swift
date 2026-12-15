import NamusSyntax

// Capabilities (spec 8.11.2, 8.12; 0.1 §8), found at step 5: the manifest's `needs` names each capability a call
// uses (N0501), and one that runs only from a person's own action runs from no other event (N0504), each at the
// callee of the call.

extension FileChecker {
    /// The capability `run` uses, if any, called at `callee` in the list `scope` says the trigger of: N0501 when
    /// `needs` doesn't name it; N0504 when it runs only from a person's own action and the list runs from another
    /// event; and, in an action, the use kept until the declaration's runs are known.
    mutating func useCapability(_ run: CallRun, at callee: SyntaxNode, in scope: LocalScope) {
        guard let name = Capabilities.used(by: run) else { return }
        usedCapabilities.insert(name)
        if !context.signatures.needs.contains(name) {
            report(.capabilityNotDeclared, at: callee.span, rule: "8.11.2", found: name,
                   step: .intermediateRepresentation, "The manifest's `needs` doesn't name `\(name)`. Add it, so the "
                   + "app's reach is listed in one place.")
        }
        guard Capabilities.needsPersonsAction(name, in: context.vocabulary) else { return }
        switch scope.trigger {
        case .event(isPersonsAction: false)?:
            reportOutsidePersonsAction(name, at: callee.span)
        case .action(let action)?:
            personsActions.addUse(name, in: action, at: callee.span)
        default:
            break
        }
    }

    /// N0504 at each use, in an action of the declaration, of a capability that runs only from a person's own
    /// action, when a list run from another event runs the action, directly or through other actions.
    mutating func reportCapabilitiesOutsidePersonsActions() {
        for use in personsActions.usesOutsidePersonsActions(runs: actionFacts.mapValues(\.runs)) {
            reportOutsidePersonsAction(use.name, at: use.callee)
        }
    }

    /// N0504 for the capability `name`, called at `callee`.
    private mutating func reportOutsidePersonsAction(_ name: String, at callee: SourceSpan) {
        report(.userActionRequired, at: callee, rule: "8.11.2", found: name, step: .intermediateRepresentation,
               "`\(name)` runs only from a person's own action, such as a tap, so it can't start from an event like "
               + "`appear`, nor from an action that one runs.")
    }
}
