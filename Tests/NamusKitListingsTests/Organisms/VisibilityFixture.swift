import Foundation
import NamusKitCore
import NamusKitListings
import NamusKitModeration

/// Which listings a person sees, for the area suites: an operator's policy in its namespace, the person's blocks read
/// once from a store in memory, the operator's deny list, and its labels on listings by their addresses.
enum VisibilityFixture {
    /// The operator whose deny list and labels count.
    static let moderator = PersonID.sample("operator-1")
    /// The namespace the operator labels in.
    static let namespace = "example.moderation"

    /// The visibility of listings for a person who blocked `blocked`, under the operator, which denies the listings at
    /// the addresses `denied` and labelled them as `labels` say.
    static func visibility(
        blocking blocked: [BlockList.Item] = [],
        denying denied: [String] = [],
        labels: [ContentLabel] = []
    ) async throws -> ListingVisibility {
        let snapshot = BlockList.Snapshot(
            items: Dictionary(uniqueKeysWithValues: blocked.map { ($0, Samples.now) }),
            updatedDate: Samples.now
        )
        let blocks = try await BlockList.reader(from: InMemoryBlockListStore(snapshot))
        let deny = DenyList(subjects: Set(denied.map { ContentID.sample($0) }))
        return ListingVisibility(
            policy: VisibilityPolicy(operators: [moderator], namespace: namespace),
            blocks: blocks,
            denyList: { deny },
            labels: { subject in labels.filter { $0.subjectID == subject.subjectID } }
        )
    }

    /// The label `value` on the listing at `address`, from `issuer`: the operator by default.
    static func label(_ value: String, on address: String, by issuer: PersonID = moderator) -> ContentLabel {
        ContentLabel(
            subjectID: .sample(address),
            namespace: namespace,
            value: value,
            issuer: issuer,
            issuedDate: Samples.now
        )
    }
}
