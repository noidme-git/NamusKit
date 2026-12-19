import SwiftUI

/// A person's whole profile, as someone deciding whether to connect with them reads it: their photos, marked with the
/// viewer's member ID; who they are and who made the profile; their own words and facts, with family details and
/// horoscope held back until asked for; how the two horoscopes match; their contact details behind acceptance and the
/// month's allowance; and the request between the two, in a bar along the bottom.
///
/// It fills the detail template with a ``ProfilePhotoGallery`` whose concealed photos never reach the screen, with the
/// ``View/watermark(_:)-(Text?)`` over it; a header of the name and age with ``VerificationBadge``s, the profile's
/// highlights, a ``DistanceText`` and a ``TagList``; ``ProfileSection``s, each asking for what it holds back; a
/// ``DataTable`` of the horoscopes' match with its total highlighted; a ``GatedContent`` and a ``QuotaMeter`` for the
/// contact details; a ``RequestActionBar`` that sends interest and saves the profile; a ``SafetyMenu`` in the toolbar
/// with Hide Profile; and a ``PersonTitle`` with the person's presence as the title. Blocking or hiding shows an
/// ``EmptyState`` that undoes it.
struct ProfileDetailPage: View {
    @State private var connection: ProfileConnection

    /// The profile of `person` in `state`, at `now`: the featured profile by default. The state sets the page up once,
    /// as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: ProfileDetailState, person: SampleProfile = SamplePeople.featured, now: Date = .now) {
        _connection = State(initialValue: ProfileConnection(state, person: person, now: now))
    }

    private var person: SampleProfile {
        connection.person
    }

    var body: some View {
        DetailTemplate(phase: connection.phase) {
            Section {
                ProfileSection(Text(verbatim: "About"), about: Text(verbatim: person.headline), facts: person.basics)
            }
            Section {
                ProfileSection(Text(verbatim: "Education and career"), facts: person.career)
            }
            Section {
                ProfileSection(
                    Text(verbatim: "Family"),
                    facts: SamplePeople.family(access: connection.detailsAccess),
                    access: connection.detailsAccess,
                    requestTitle: Text(verbatim: "Request Family Details")
                ) {
                    connection.requestDetails()
                }
            }
            Section {
                ProfileSection(
                    Text(verbatim: "Horoscope"),
                    facts: SamplePeople.horoscope(access: connection.horoscopeAccess),
                    access: connection.horoscopeAccess,
                    requestTitle: Text(verbatim: "Request Horoscope")
                ) {
                    connection.requestHoroscope()
                }
            }
            Section {
                DataTable(
                    columns: SamplePeople.compatibilityColumns,
                    rows: SamplePeople.compatibilityRows,
                    highlightedRow: SamplePeople.compatibilityTotalRow
                )
            } header: {
                Text(verbatim: "How your horoscopes match")
            }
            Section {
                ProfileContact(connection: $connection)
            } header: {
                Text(verbatim: "Contact details")
            }
        } media: {
            ProfilePhotoGallery(
                person.photos(access: connection.photoAccess),
                selection: $connection.photo,
                access: connection.photoAccess,
                reason: .request,
                message: Text(verbatim: "\(person.name) shares more photos when asked."),
                requestTitle: Text(verbatim: "Request Photos")
            ) {
                connection.requestPhotos()
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            .watermark(SamplePeople.viewerID)
        } header: {
            ProfileDetailHeader(person: person)
        } bar: {
            RequestActionBar(
                status: connection.status,
                sendTitle: Text(verbatim: "Send Interest"),
                expiresAt: connection.expiresAt,
                isSaved: $connection.isSaved
            ) { action in
                connection.perform(action)
            }
        } menu: {
            SafetyMenu(
                name: person.name,
                reasons: SamplePeople.reportReasons,
                reportQuestion: Text(verbatim: "Why are you reporting this profile?"),
                blockMessage: Text(verbatim: "\(person.name) won't see your profile or be able to contact you.")
            ) { _, _ in
                // The sample has nowhere to send a report: the form says it went.
            } block: {
                connection.block()
            } more: {
                Button(String("Hide Profile"), systemImage: "eye.slash") {
                    connection.hide()
                }
            }
        } empty: {
            ProfileRemovedState(removal: connection.removal, name: person.name) {
                connection.restore()
            }
        } failure: {
            EmptyState(
                failure: Text(verbatim: "Couldn't load this profile"),
                description: Text(verbatim: "Check your connection, then try again.")
            ) {
                connection.reload()
            }
        }
        .navigationTitle(Text(verbatim: person.name))
        .toolbar {
            ToolbarItem(placement: .principal) {
                PersonTitle(
                    person.name,
                    image: person.firstVisiblePhoto(access: connection.photoAccess),
                    colorSeed: person.id,
                    presence: person.presence
                )
            }
        }
    }
}

/// The top of a person's profile: their name and age as a heading with what's been checked, who made the profile and
/// whether they're new here, where they live and how far away, and what they like doing.
private struct ProfileDetailHeader: View {
    let person: SampleProfile

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let summary = person.summary()
        VStack(alignment: .leading, spacing: theme.spacing.small) {
            HStack(alignment: .firstTextBaseline, spacing: theme.spacing.xSmall) {
                summary.nameAndAge
                    .textRole(.title)
                    .viewAccessibility(ViewAccessibility(traits: .isHeader))
                ForEach(summary.verifications, id: \.self) { kind in
                    VerificationBadge(kind)
                }
            }
            if let managedBy = person.managedBy {
                HighlightLabel(highlight: managedBy)
            }
            if let newHere = person.newHere {
                HighlightLabel(highlight: newHere)
            }
            FlowStack(spacing: \.small) {
                Text(verbatim: person.city)
                DistanceText(summary.distance)
            }
            .textRole(.secondary)
            TagList(person.interests)
        }
    }
}

/// A person's contact details: held back until the two are connected, then shown for one of the month's contact
/// views, with how many are left and when more come.
private struct ProfileContact: View {
    @Binding var connection: ProfileConnection

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            switch connection.contactAccess {
            case .afterAcceptance:
                GatedContent(
                    state: .locked,
                    reason: .acceptance,
                    message: Text(verbatim: "Contact details show once one of you accepts the other's interest.")
                ) {
                    facts
                }
            case .viewable, .shown:
                GatedContent(
                    state: connection.contactAccess == .shown ? .unlocked : .locked,
                    reason: .plan,
                    message: Text(verbatim: "Viewing them uses one of this month's contact views."),
                    actionTitle: Text(verbatim: "View Contact Details")
                ) {
                    connection.viewContact()
                } content: {
                    facts
                }
            case .exhausted:
                GatedContent(
                    state: .locked,
                    reason: .plan,
                    message: Text(verbatim: "You've used this month's contact views. More come when they renew.")
                ) {
                    facts
                }
            }
            if connection.contactAccess != .afterAcceptance {
                QuotaMeter(connection.contactViews, noun: Text(verbatim: "contact views"))
            }
        }
    }

    /// The details, concealed until shown, so they never reach the screen before.
    private var facts: some View {
        FactList(
            Text(verbatim: "Phone and email"),
            facts: connection.person.contact(isShown: connection.contactAccess == .shown)
        )
    }
}

/// What a blocked or hidden profile shows in its place, with the way to undo it.
private struct ProfileRemovedState: View {
    let removal: ProfileRemoval?
    let name: String
    let restore: () -> Void

    var body: some View {
        if removal == .hidden {
            EmptyState(
                Text(verbatim: "You hid \(name)'s profile"),
                systemImage: "eye.slash",
                description: Text(verbatim: "It won't show in your matches or searches.")
            ) {
                Button(String("Show Profile Again"), action: restore)
            }
        } else {
            EmptyState(
                Text(verbatim: "You blocked \(name)"),
                systemImage: "hand.raised",
                description: Text(verbatim: "\(name) can't see your profile or contact you.")
            ) {
                Button(String("Unblock"), action: restore)
            }
        }
    }
}

#Preview("Profile detail") {
    PagePreview(.profileDetail) { (state: ProfileDetailState) in
        ProfileDetailPage(state: state)
    }
}
