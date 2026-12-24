import NamusKitCore
import NamusKitUITesting
import SwiftUI
@testable import NamusKitUI
@testable import NamusKitUIGallery

extension LogCoverageTests {
    /// What one of the profile samples writes, as ``duty(of:)`` asks; the gallery draws these samples with
    /// `ProfileSampleView`.
    static func profileDuty(of sample: ProfileSample) -> Duty { // swiftlint:disable:this cyclomatic_complexity
        switch sample {
        case .requestActionBarNotSent, .requestActionBarReceived, .requestActionBarSent, .requestActionBarAccepted:
            .writes(.requestActionBar)
        case .requestRowReceived, .requestRowSent:
            .writes(.requestRow)
        case .profileTile:
            .writes(.profileTile)
        case .profileTileHidden:
            // No button of its own while hidden: its gate writes.
            .writes(.gatedContent)
        case .safetyMenu:
            .writes(.safetyMenu)
        case .profilePhotoGallery, .profilePhotoGalleryConcealed:
            .writes(.profilePhotoGallery)
        case .profileSection:
            .writes(.profileSection)
        case .profileCard, .profileCardShort:
            .writes(.profileCard)
        case .verificationList:
            .writes(.verificationList)
        case .matchBreakdown, .matchBreakdownNoScore:
            .writes(.matchBreakdown)
        case .answerCard, .answerCardPoll:
            .writes(.answerCard)
        case .celebrationOverlay, .celebrationOverlaySparkle:
            .writes(.celebrationOverlay)
        case .photoSlotGrid, .photoSlotGridLarge, .photoSlotGridVideo:
            .writes(.photoSlotGrid)
        }
    }

    /// Draws a ``PhotoSlotGrid`` whose third photo's upload then fails, which it writes, then adds a photo and a video,
    /// moves, makes the main one, hides, tries again and removes photos through the seams its slots, its menu, its
    /// overlay and VoiceOver's actions call, and returns what it writes. Its overlays write their own.
    static func drivePhotoSlotGrid(_ log: Log) -> [Written] {
        let photos = HeldValue([
            PhotoSlotGrid.Photo(id: appText, image: ImageReference(id: appText)),
            PhotoSlotGrid.Photo(id: "second", image: ImageReference(id: appText)),
            PhotoSlotGrid.Photo(id: "third", image: ImageReference(id: appText), upload: .transferring(progress: nil))
        ])
        func grid() -> some View {
            PhotoSlotGrid(photos.binding, maximum: 4, offersConcealing: true, onAdd: {}, onRetry: { _ in })
                .frame(width: 300)
                .log(log)
        }
        let stage = Stage(grid())
        photos.value[2].upload = .failed
        stage.show(grid())
        let events = PhotoSlotGridEvents(log: log)
        PhotoSlotGridLook.add(.photo, events: events) { _ in }
        PhotoSlotGridLook.add(.video, events: events) { _ in }
        for action in [PhotoSlotGridLook.Action.moveLater, .makeMain, .conceal, .retry, .remove] {
            PhotoSlotGridLook.perform(action, on: appText, photos: photos.binding, events: events) { _ in }
        }
        return [
            Written(.warning, "uploadFailed slot=2"),
            Written(.info, "addTapped kind=photo"),
            Written(.info, "addTapped kind=video"),
            Written(.info, "reordered from=0 to=1"), Written(.info, "mainSet slot=1"),
            Written(.info, "privacyChanged slot=0 isConcealed=true"), Written(.info, "retryTapped slot=0"),
            Written(.info, "removed slot=0")
        ]
    }

    /// Shows a ``CelebrationOverlay`` and takes it away, which it writes, then taps its actions through the seams its
    /// buttons, VoiceOver's escape and the Escape key call, and returns what it writes.
    static func driveCelebrationOverlay(_ log: Log) -> [Written] {
        func overlay(isShown: Bool) -> some View {
            Shown(isShown: isShown) {
                CelebrationOverlay(
                    Text(verbatim: appText),
                    message: Text(verbatim: appText),
                    people: [Avatar(appText)],
                    primary: BarAction(appText) {}
                )
                .frame(width: 340, height: 520)
            }
            .log(log)
        }
        let stage = Stage(overlay(isShown: true))
        stage.show(overlay(isShown: false))
        let events = CelebrationOverlayEvents(log: log)
        let action = BarAction(appText) {}
        CelebrationOverlayLook.primary(action, events: events)
        CelebrationOverlayLook.secondary(action, source: .escape, events: events)
        CelebrationOverlayLook.escape(action, source: .keyboard, events: events)
        return [
            Written(.notice, "shown people=1"),
            Written(.notice, "dismissed"),
            Written(.info, "primaryTapped"),
            Written(.info, "secondaryTapped source=escape"),
            Written(.info, "secondaryTapped source=keyboard")
        ]
    }

    /// Draws an ``AnswerCard``, which writes nothing as it shows, then likes the answer and taps Comment through the
    /// seams its heart and its button call, and returns what it writes.
    static func driveAnswerCard(_ log: Log) -> [Written] {
        let isLiked = HeldValue(false)
        _ = Stage(
            AnswerCard(Text(verbatim: appText), answer: Text(verbatim: appText), isLiked: isLiked.binding) {}
                .frame(width: 340)
                .log(log)
        )
        let events = AnswerCardEvents(log: log)
        AnswerCardLook.liked(isLiked.binding, events: events).wrappedValue = true
        AnswerCardLook.comment(events: events) {}
        return [Written(.info, "likeToggled isOn=true"), Written(.info, "commentTapped")]
    }

    /// Draws a ``MatchBreakdown``, which writes nothing as it shows, then hides its criteria through the seam its
    /// header calls, and returns what it writes.
    static func driveMatchBreakdown(_ log: Log) -> [Written] {
        let criterion = MatchBreakdown.Criterion(id: appText, title: Text(verbatim: appText), match: .matches)
        _ = Stage(MatchBreakdown(Text(verbatim: appText), score: 0.5, criteria: [criterion]).frame(width: 340).log(log))
        let motion = ResolvedTheme(theme: .solid, settings: .standard).motion
        let isExpanded = HeldValue(true)
        MatchBreakdownLook.toggle(isExpanded.binding, motion: motion, events: MatchBreakdownEvents(log: log))
        return [Written(.info, "criteriaToggled isExpanded=false")]
    }

    /// Draws a ``VerificationList``, which writes how many checks are verified, then taps Verify on a check of the
    /// app's own through the seam its rows call, and returns what it writes.
    static func driveVerificationList(_ log: Log) -> [Written] {
        let kind = VerificationKind.custom(id: appText, title: Text(verbatim: appText), systemImage: "shield")
        let items = [
            VerificationList.Item(Text(verbatim: appText), kind: .phone, status: .verified),
            VerificationList.Item(
                Text(verbatim: appText),
                kind: kind,
                status: .notStarted,
                detail: Text(verbatim: appText)
            )
        ]
        _ = Stage(VerificationList(items) { _ in }.frame(width: 360).log(log))
        VerificationListLook.verify(kind, events: VerificationListEvents(log: log)) { _ in }
        return [Written(.debug, "shown verified=1 total=2"), Written(.info, "verifyTapped kind=custom id=<redacted>")]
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
    /// its Accept call, and returns what it writes. Performing is async, so its tests drive a failure.
    static func driveRequestRow(_ log: Log) -> [Written] {
        let profile = ProfileSummary(id: appText, name: appText, age: 30)
        _ = Stage(
            RequestRow(profile, status: .received, date: .now, detail: Text(verbatim: appText)) {} perform: { _ in }
                .frame(width: 360)
                .log(log)
        )
        let events = RequestRowEvents(log: log)
        RequestRowLook.open(profile.id, events: events) {}
        _ = RequestRowLook.choose(.accept, id: profile.id, work: RequestActionWork(), events: events)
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
