/// Something a person asked a people screen to do, in the words its log uses: "Couldn't block <id:3fa9c1>".
enum PersonAction: String, Sendable, CaseIterable {
    case acceptRequest = "accept the request from"
    case declineRequest = "decline the request from"
    case cancelRequest = "take back the request to"
    case resendRequest = "ask again"
    case sendRequest = "ask"
    case block = "block"
    case unblock = "unblock"
    case remove = "remove"
    case markVerified = "mark verified"
    case markUnverified = "mark unverified"
    case setNickname = "change the nickname of"
    case mute = "mute"
    case unmute = "unmute"
    case share = "share"
}
