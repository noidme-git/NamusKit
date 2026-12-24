import NamusKitUI
import SwiftUI

/// The states a share-code screen is shown in: the person's own code; the same just after a reset, with its new link
/// and a note that the old one no longer works; and a group's invite code, which only the group's admins may reset.
enum ShareCodeState: PageState {
    case yourCode
    case linkReset
    case groupInvite

    static let gallery = ShareCodeState.yourCode
}

/// A code people scan to reach the person using the app or to join one of their groups, as the page keeps it: whose
/// it is, what it's called, and the link it holds, which ends in a token the app's server issues, and a reset replaces
/// with a new one. Its links stand for the app's server's, on a domain kept for examples, so none leads anywhere.
struct InviteCode: Equatable {
    /// Whose code it is.
    enum Owner: Equatable {
        /// The person using the app: people who scan it can add them as a contact.
        case person
        /// A group they're in: people who scan it can join it.
        case group(SampleGroup)
    }

    /// The domain the links are on: one kept for examples.
    static let host = "example.com"

    /// Whose code it is.
    let owner: Owner
    /// The link's last part, which names the code to the server: the token the server issued for it. A real token is
    /// random and long, 128 bits or more, so nobody can guess one or work it out from another; it's never made from a
    /// count, its owner or anything else a person could know. The sample's tokens stand for the server's: a fixed one
    /// for each state, so the gallery draws the same code each time, and a new one from ``issueToken()`` at each reset.
    private(set) var token: String
    /// Whether the link was reset since the page opened, or before, as the state after a reset shows.
    private(set) var wasReset = false

    /// The code in `state`: the person's, the person's after a reset, or the first sample group's.
    init(_ state: ShareCodeState) {
        switch state {
        case .yourCode:
            owner = .person
            token = "T4kQ9vLm2XcR7wZp1sNb8e"
        case .linkReset:
            owner = .person
            token = "Hy6Jd3uF0aWq5gKt9rMo2v"
            wasReset = true
        case .groupInvite:
            owner = .group(SampleChats.group("g201"))
            token = "Bn1Ce7Ps4Vx8Lh2Gz5Yi0k"
        }
    }

    /// What the code is called, as the screen's title and the code's label: the person's own, or a group's.
    var name: String {
        switch owner {
        case .person: "Your code"
        case .group: "Group code"
        }
    }

    /// The link the code holds, on ``host``: a contact's on the "add" path, a group's on the "join" path, then the
    /// ``token``. One value the page shares as it is, and draws and copies as its text.
    var link: URL {
        var link = URLComponents()
        link.scheme = "https"
        link.host = Self.host
        link.path = "/\(path)/\(token)"
        guard let url = link.url else {
            preconditionFailure("An https link to a host, with a path that starts with a slash, is always a URL.")
        }
        return url
    }

    /// Whether the person may reset the link: their own, always; a group's only as one of its admins, which the
    /// person using the app is in none of the sample's groups.
    var canReset: Bool {
        owner == .person
    }

    /// Replaces the link with one ending in `token`, a new one the server issued, where the person may reset it; the
    /// old link and code stop working.
    mutating func reset(to token: String) {
        guard canReset else { return }
        self.token = token
        wasReset = true
    }

    /// A new token, standing in for the one the app's server issues at a reset: 128 random bits, in base 64 for links.
    static func issueToken() -> String {
        var generator = SystemRandomNumberGenerator()
        let bytes = (0..<16).map { _ in UInt8.random(in: .min ... .max, using: &generator) }
        return Data(bytes).base64EncodedString()
            .replacing("+", with: "-")
            .replacing("/", with: "_")
            .replacing("=", with: "")
    }

    /// The link's path before the token: what the server does with it, for the owner.
    private var path: String {
        switch owner {
        case .person: "add"
        case .group: "join"
        }
    }
}

/// The screen where people share a way to reach them: their code for others to scan, the link it holds, sharing it,
/// scanning someone else's, and a reset that makes a new link and code once they confirm it. A group's invite code is
/// shared the same way, but only its admins may reset it, so the page offers no reset there and says why.
///
/// It fills the share-code template with a ``QRCodeImage`` of the link, a ``CopyableText`` of it, a `ShareLink` of the
/// link itself, and a button that opens the app's scanner, which stays in the app: the page shows a stand-in, under
/// the button's words. After a reset, a ``Banner`` says the old link and code no longer work.
struct ShareCodePage: View {
    @State private var code: InviteCode
    @State private var showsResetNotice: Bool
    @State private var isScanning = false

    /// The page in `state`. The state sets the page up once, as it opens; the shell draws a state it switches to
    /// afresh, with `.id(state)`.
    init(state: ShareCodeState) {
        let code = InviteCode(state)
        _code = State(initialValue: code)
        _showsResetNotice = State(initialValue: code.wasReset)
    }

    var body: some View {
        let link = code.link
        ShareCodeTemplate(
            resetTitle: code.canReset ? Text(verbatim: "Reset Link") : nil,
            resetMessage: code.canReset ? Text(verbatim: Self.resetMessage) : nil,
            code: {
                QRCodeImage(link.absoluteString, label: Text(verbatim: code.name))
            },
            header: {
                ShareCodeHeader(owner: code.owner, showsResetNotice: $showsResetNotice)
            },
            link: {
                CopyableText(link.absoluteString, label: Text(verbatim: "Link"))
            },
            share: {
                ShareLink(item: link)
            },
            scan: {
                Button(Self.scanTitle, systemImage: "qrcode.viewfinder") {
                    isScanning = true
                }
            },
            reset: code.canReset ? resetLink : nil
        )
        .navigationTitle(Text(verbatim: code.name))
        .sheet(isPresented: $isScanning) {
            Self.scanner
        }
    }

    /// What scanning someone else's code is called: the button's words, and the title of the scanner it opens.
    static let scanTitle = "Scan a Code"

    /// The app's scanner, which stays in the app: what it asks people to do.
    static var scanner: StandInSheet {
        StandInSheet(
            title: scanTitle,
            heading: "Point your camera at a code",
            systemImage: "qrcode.viewfinder",
            message: "It's read as soon as it's inside the frame."
        )
    }

    /// What a reset does, asked before it runs.
    private static let resetMessage =
        "Your old link and code stop working. People who have them can't use them to reach you."

    /// Makes a new link and code, from a token the stand-in server issues, and says the old ones no longer work.
    private func resetLink() {
        code.reset(to: InviteCode.issueToken())
        showsResetNotice = true
    }
}

/// Who a code is for, above it: the person's photo and name and what scanning their code does, or the group's; with,
/// after a reset, a note that the old link and code no longer work.
private struct ShareCodeHeader: View {
    let owner: InviteCode.Owner
    @Binding var showsResetNotice: Bool

    @Environment(\.resolvedTheme) private var theme

    var body: some View {
        VStack(spacing: theme.spacing.medium) {
            Banner(
                String("Link reset"),
                message: Text(verbatim: "Your old link and code no longer work."),
                systemImage: "checkmark.circle",
                tone: .success,
                isPresented: $showsResetNotice
            )
            switch owner {
            case .person:
                let profile = ProfileDraft.Fields()
                Avatar(profile.name, colorSeed: SamplePeople.viewerID, size: .large)
                    .photo(SamplePeople.ownPhoto)
                name(profile.name)
                Text(verbatim: "People who scan your code can add you as a contact.")
                    .textRole(.secondary)
            case .group(let group):
                Avatar(group.name, colorSeed: group.id, size: .large)
                name(group.name)
                Text(verbatim: "Anyone with this link can join the group. Share it only with people you trust.")
                    .textRole(.secondary)
                Text(verbatim: "Only the group's admins can reset its link.")
                    .textRole(.secondary)
            }
        }
        .multilineTextAlignment(.center)
    }

    /// The name, as the screen's heading.
    private func name(_ name: String) -> some View {
        Text(verbatim: name)
            .textRole(.title)
            .viewAccessibility(ViewAccessibility(traits: .isHeader))
    }
}

#Preview("Share code") {
    PagePreview(.shareCode) { (state: ShareCodeState) in
        ShareCodePage(state: state)
    }
}
