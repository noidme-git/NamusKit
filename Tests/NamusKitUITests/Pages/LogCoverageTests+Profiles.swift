import NamusKitCore
import SwiftUI
@testable import NamusKitUI

extension LogCoverageTests {
    /// What one of the profile samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ProfileSampleView`.
    static func profileDuty(of sample: ProfileSample) -> Duty {
        switch sample {
        case .requestActionBarNotSent, .requestActionBarReceived, .requestActionBarSent, .requestActionBarAccepted:
            .writes(.requestActionBar)
        case .requestRowReceived, .requestRowSent:
            .writes(.requestRow)
        case .profileTile, .profileTileHidden:
            .writes(.profileTile)
        case .safetyMenu:
            .writes(.safetyMenu)
        case .profilePhotoGallery, .profilePhotoGalleryConcealed:
            .writes(.profilePhotoGallery)
        case .profileSection:
            .writes(.profileSection)
        case .profileCard, .profileCardShort:
            .writes(.profileCard)
        }
    }

    /// Draws a ``ProfileCard``, then opens the whole profile through the seam its button and its action call, and
    /// returns what it writes.
    static func driveProfileCard(_ log: Log) -> [Written] {
        let profile = ProfileSummary(id: appText, name: appText, age: 30, headline: Text(verbatim: appText))
        _ = Stage(ProfileCard(profile) {}.frame(width: 300, height: 560).log(log))
        ProfileCardLook.expand(profile.id, events: ProfileCardEvents(log: log)) {}
        return [Written(.debug, "appeared id=<redacted>"), Written(.info, "expandTapped id=<redacted>")]
    }

    /// Draws a ``RequestRow`` for a request received, then opens it and taps Accept through the seams its button and
    /// its Accept call, and returns what it writes.
    static func driveRequestRow(_ log: Log) -> [Written] {
        let profile = ProfileSummary(id: appText, name: appText, age: 30)
        _ = Stage(
            RequestRow(profile, status: .received, date: .now, detail: Text(verbatim: appText)) {} perform: { _ in }
                .frame(width: 360)
                .log(log)
        )
        let events = RequestRowEvents(log: log)
        RequestRowLook.open(profile.id, events: events) {}
        _ = RequestRowLook.choose(.accept, id: profile.id, events: events)
        return [Written(.info, "opened id=<redacted>"), Written(.info, "tapped action=accept id=<redacted>")]
    }

    /// Draws a ``RequestActionBar`` for a request received, which writes where it stands, then taps Accept through
    /// the seam its button calls, and returns what it writes. Performing is async, so its tests drive the run and a
    /// failure.
    static func driveRequestActionBar(_ log: Log) -> [Written] {
        _ = Stage(RequestActionBar(status: .received) { _ in }.frame(width: 360).log(log))
        _ = RequestActionBarLook.tap(.accept, events: RequestActionBarEvents(log: log))
        return [Written(.debug, "status status=received"), Written(.info, "tapped action=accept")]
    }

    /// Draws a ``ProfileTile``, then opens it through the seam its button calls, and returns what it writes.
    static func driveProfileTile(_ log: Log) -> [Written] {
        let profile = ProfileSummary(id: appText, name: appText, age: 30)
        _ = Stage(ProfileTile(profile, isNew: true) {}.frame(width: 180).log(log))
        ProfileTileLook.open(profile.id, events: ProfileTileEvents(log: log)) {}
        return [Written(.info, "opened id=<redacted>")]
    }

    /// Draws a ``SafetyMenu``, then chooses Report through the seam its item calls, and returns what it writes.
    /// Blocking and reporting are async, so its tests drive them, with their failures.
    static func driveSafetyMenu(_ log: Log) -> [Written] {
        _ = Stage(
            SafetyMenu(
                name: appText,
                reasons: [ReportForm.Reason(id: appText, title: Text(verbatim: appText))],
                reportQuestion: Text(verbatim: appText),
                report: { _, _ in },
                block: {}
            )
            .log(log)
        )
        _ = SafetyMenuLook.choose(.report, events: SafetyMenuEvents(log: log))
        return [Written(.info, "chosen action=report")]
    }

    /// Draws a ``ProfilePhotoGallery``, then taps its photo's trailing half through the seam the half calls, and
    /// returns what it writes.
    static func driveProfilePhotoGallery(_ log: Log) -> [Written] {
        let photos: [ProfileSummary.Photo] = [
            .visible(id: appText, image: ImageReference(id: appText)),
            .concealed(id: "second", preview: nil)
        ]
        _ = Stage(ProfilePhotoGallery(photos, selection: .constant(0)).frame(width: 300, height: 400).log(log))
        var selection = 0
        ProfilePhotoGalleryLook.tap(
            .trailing,
            selection: &selection,
            count: photos.count,
            events: ProfilePhotoGalleryEvents(log: log)
        )
        return [Written(.info, "halfTapped side=trailing")]
    }

    /// Draws a ``ProfileSection`` with a hidden fact, then asks for it through the seam its button calls, and returns
    /// what it writes.
    static func driveProfileSection(_ log: Log) -> [Written] {
        let facts = [Fact(id: appText, label: Text(verbatim: appText), value: .concealed)]
        _ = Stage(ProfileSection(Text(verbatim: appText), facts: facts) {}.frame(width: 360).log(log))
        ProfileSectionLook.requestTapped(
            hiddenCount: ProfileSectionLook.hiddenCount(facts),
            events: ProfileSectionEvents(log: log)
        ) {}
        return [Written(.info, "requestTapped hidden=1")]
    }
}
