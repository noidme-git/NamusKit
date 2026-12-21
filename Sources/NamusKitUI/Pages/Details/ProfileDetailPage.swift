import SwiftUI

/// A person's whole profile, as someone deciding whether to connect with them reads it: their photos, marked with the
/// viewer's member ID; who they are and who made the profile; their own words and facts, with family details and
/// horoscope held back until asked for; how the two horoscopes match; their contact details behind acceptance and the
/// month's allowance; and the interest between the two, in a bar along the bottom.
///
/// The page as it opens where nothing keeps requests, as the gallery, the deck, the matches and the notifications open
/// it: it keeps the interest between the two itself, and draws the ``ProfileScreen`` with it. The requests page opens
/// the screen with its inbox's interest instead, so an answer there is the inbox's.
struct ProfileDetailPage: View {
    @State private var interest: SampleRequest
    private let connection: ProfileConnection

    /// The profile of `person` in `state`, at `now`: the featured profile by default. The state sets the page up once,
    /// the interest and the rest, as it opens; the shell draws a state it switches to afresh, with `.id(state)`.
    init(state: ProfileDetailState, person: SampleProfile = SamplePeople.featured, now: Date = .now) {
        _interest = State(initialValue: SampleRequest.interest(state, with: person.id, at: now))
        connection = ProfileConnection(state, person: person, now: now)
    }

    /// The profile of `person` at `now`, opened where nothing keeps requests: the interest between the two starts as
    /// the sample's requests have it, read once as the page opens.
    init(person: SampleProfile, now: Date = .now) {
        _interest = State(initialValue: SamplePeople.interest(with: person.id, at: now))
        connection = ProfileConnection(person: person, now: now)
    }

    var body: some View {
        ProfileScreen(connection, interest: $interest)
    }
}

/// A person's whole profile as every page that shows one draws it, with the interest between the two as whoever
/// opened it keeps it: its bar shows that interest where it stands, and sends, answers and takes it back through the
/// request's own rules, while the profile shows.
///
/// It fills the detail template with a ``ProfilePhotoGallery`` whose concealed photos never reach the screen, with the
/// ``View/watermark(_:)-(Text?)`` over a photo they share; a header of the name and age with ``VerificationBadge``s,
/// the profile's highlights, a ``DistanceText`` and a ``TagList``; ``ProfileSection``s, each asking for what it holds
/// back; a ``DataTable`` of the horoscopes' match with its total highlighted; a ``GatedContent`` and a ``QuotaMeter``
/// for the contact details; a ``RequestActionBar`` that sends interest and saves the profile; a ``SafetyMenu`` in the
/// toolbar with Hide Profile; and a ``PersonTitle`` with the person's presence as the title. Blocking or hiding shows
/// an ``EmptyState`` that undoes it, with no bar, a menu that only reports, and the title without the person's photo
/// or presence, as before the profile loads.
struct ProfileScreen: View {
    @State private var connection: ProfileConnection
    @Binding private var interest: SampleRequest

    /// The profile `connection` is about, starting where it stands, read once as the screen opens; `interest` is the
    /// interest between the two, kept by whoever opened the profile.
    init(_ connection: ProfileConnection, interest: Binding<SampleRequest>) {
        _connection = State(initialValue: connection)
        _interest = interest
    }

    private var person: SampleProfile {
        connection.person
    }

    var body: some View {
        let access = connection.access(with: interest)
        let photos = person.photos(access: access.photos)
        let shows = connection.showsProfile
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
                    facts: person.familyFacts(access: access.family),
                    access: access.family,
                    requestTitle: Text(verbatim: "Request Family Details")
                ) {
                    connection.ask(for: .family)
                }
            }
            Section {
                ProfileSection(
                    Text(verbatim: "Horoscope"),
                    facts: person.horoscopeFacts(access: access.horoscope),
                    access: access.horoscope,
                    requestTitle: Text(verbatim: SampleRequestKind.horoscope.sendTitle)
                ) {
                    connection.ask(for: .horoscope)
                }
            }
            Section {
                DataTable(
                    columns: SamplePeople.compatibilityColumns,
                    rows: person.compatibilityRows,
                    highlightedRow: SamplePeople.compatibilityTotalRow
                )
            } header: {
                Text(verbatim: "How your horoscopes match")
            }
            Section {
                ProfileContact(connection: $connection, interest: interest)
            } header: {
                Text(verbatim: "Contact details")
            }
        } media: {
            ProfilePhotoGallery(
                photos,
                selection: $connection.photo,
                access: access.photos,
                reason: .request,
                message: Text(verbatim: "\(person.name) shares more photos when asked."),
                requestTitle: Text(verbatim: SampleRequestKind.photos.sendTitle)
            ) {
                connection.ask(for: .photos)
            }
            .aspectRatio(3 / 4, contentMode: .fit)
            // The mark goes over a photo they share, and never over the words and button of one kept back.
            .watermark(person.isPhotoVisible(at: connection.photo, access: access.photos) ? SamplePeople.viewerID : nil)
        } header: {
            ProfileDetailHeader(person: person)
        } bar: {
            if shows {
                RequestActionBar(
                    status: interest.status,
                    sendTitle: Text(verbatim: SampleRequestKind.interest.sendTitle),
                    expiresAt: interest.expiresAt,
                    isSaved: $connection.isSaved
                ) { action in
                    connection.perform(action, on: &interest)
                }
            }
        } menu: {
            // Once blocked or hidden, or before the profile loads, the menu only reports: there's no one to block or
            // hide.
            SafetyMenu(
                name: person.name,
                reasons: SamplePeople.reportReasons,
                reportQuestion: Text(verbatim: "Why are you reporting this profile?"),
                blockMessage: Text(verbatim: "\(person.name) won't see your profile or be able to contact you."),
                report: { _, _ in
                    // The sample has nowhere to send a report: the form says it went.
                },
                block: shows ? { connection.block() } : nil,
                more: {
                    if shows {
                        Button(String("Hide Profile"), systemImage: "eye.slash") {
                            connection.hide()
                        }
                    }
                }
            )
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
                    image: shows ? person.firstVisiblePhoto(access: access.photos) : nil,
                    colorSeed: person.id,
                    presence: shows ? person.presence : .hidden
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
            ForEach(Array(person.highlights.enumerated()), id: \.offset) { _, highlight in
                Label {
                    highlight.title
                } icon: {
                    if let systemImage = highlight.systemImage {
                        Icon(systemImage: systemImage, coloring: .inherited)
                    }
                }
                .labelStyle(.caption(tone: highlight.tone))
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
struct ProfileContact: View {
    /// Where things stand on the profile, which a contact view is spent through.
    @Binding var connection: ProfileConnection
    /// The interest between the two, which connects them once accepted.
    let interest: SampleRequest

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        let contactAccess = connection.access(with: interest).contact
        VStack(alignment: .leading, spacing: theme.spacing.medium) {
            switch contactAccess {
            case .afterAcceptance:
                GatedContent(
                    state: .locked,
                    reason: .acceptance,
                    message: Text(verbatim: "Contact details show once one of you accepts the other's interest.")
                ) {
                    facts(isShown: false)
                }
            case .viewable, .shown:
                GatedContent(
                    state: contactAccess == .shown ? .unlocked : .locked,
                    reason: .plan,
                    message: Text(verbatim: "Viewing them uses one of this month's contact views."),
                    actionTitle: Text(verbatim: "View Contact Details")
                ) {
                    connection.viewContact(with: interest)
                } content: {
                    facts(isShown: contactAccess == .shown)
                }
            case .exhausted:
                GatedContent(
                    state: .locked,
                    reason: .plan,
                    message: Text(verbatim: "You've used this month's contact views. More come when they renew.")
                ) {
                    facts(isShown: false)
                }
            }
            if contactAccess != .afterAcceptance {
                QuotaMeter(connection.contactViews, noun: Text(verbatim: "contact views"))
            }
        }
    }

    /// The details, concealed until `isShown`, so they never reach the screen before.
    private func facts(isShown: Bool) -> some View {
        FactList(Text(verbatim: "Phone and email"), facts: connection.person.contact(isShown: isShown))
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
