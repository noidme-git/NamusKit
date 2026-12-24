import Foundation
import NamusKitCore
import NamusKitModeration
import NamusKitNostr

extension OperatorFeed {
    /// Takes the labels `event` holds, when they're the operator's in its namespace and vocabulary: on the subjects
    /// it follows, as their labels, and a removal, on any subject, into the deny list.
    func take(_ event: Event) {
        guard let (taken, labelled) = takenValues(of: event),
              let issuer = LabelTargets.person(for: event.author, keys: keys) else { return }
        takenCount += 1
        let isRemoval = taken.contains(removal)
        var denied = false
        for subject in LabelTargets.subjects(in: labelled, keys: keys) {
            if label(subject.identifier, with: taken, by: issuer, at: event.createdAt) {
                announce(.labels(subject.identifier))
            }
            if isRemoval {
                denied = deny(subject.identifier, person: subject.person) || denied
            }
        }
        guard isRemoval else { return }
        if denied {
            kept.denyList.updatedDate = max(kept.denyList.updatedDate ?? .distantPast, event.createdAt)
            hasUnkeptDenial = true
        }
        noteRemoval(at: event.createdAt)
    }

    /// The values of the labels in `event` the feed takes, in order, and what they're on; nil when it takes none: for
    /// an event that isn't an operator's label, and one whose labels are all outside the namespace or the vocabulary.
    private func takenValues(of event: Event) -> (values: [String], targets: [LabelEvent.Target])? {
        guard event.kind == .label, operators.contains(event.author) else {
            ignoredCount += 1
            log.warning("Ignored an event that isn't an operator's label")
            return nil
        }
        guard let labels = try? LabelEvent(parsing: event) else {
            ignoredCount += 1
            log.warning("Ignored a label event that labels nothing")
            return nil
        }
        let taken = labels.labels.filter { $0.namespace == namespace && values.contains($0.value) }.map(\.value)
        let ignored = labels.labels.count - taken.count
        if ignored > 0 {
            ignoredCount += ignored
            log.debug("Ignored \(ignored) labels outside the namespace or its vocabulary")
        }
        let unique = Set(taken).sorted()
        return unique.isEmpty ? nil : (unique, labels.targets)
    }

    /// Puts `values`, as `issuer` put them on at `date`, on the followed subject `identifier`; whether its labels
    /// changed. A subject the feed doesn't follow keeps no labels.
    private func label(_ identifier: ContentID, with values: [String], by issuer: PersonID, at date: Date) -> Bool {
        guard targets.identifiers.contains(identifier) else { return false }
        var changed = false
        for value in values {
            let label = ContentLabel(
                subjectID: identifier, namespace: namespace, value: value, issuer: issuer, issuedDate: date
            )
            changed = add(label) || changed
        }
        return changed
    }

    /// Adds `label` to its subject's, or dates the same label anew; false when the subject has it already, as new.
    private func add(_ label: ContentLabel) -> Bool {
        var labels = labelsByID[label.subjectID] ?? []
        if let index = labels.firstIndex(where: {
            $0.issuer == label.issuer && $0.namespace == label.namespace && $0.value == label.value
        }) {
            guard labels[index].issuedDate < label.issuedDate else { return false }
            labels[index] = label
        } else {
            labels.append(label)
        }
        labelsByID[label.subjectID] = labels
        return true
    }

    /// Puts a subject, or the person it is, in the deny list; false when it's there already.
    private func deny(_ identifier: ContentID, person: PersonID?) -> Bool {
        if let person {
            return kept.denyList.people.insert(person).inserted
        }
        return kept.denyList.subjects.insert(identifier).inserted
    }
}
