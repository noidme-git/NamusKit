import Foundation
import SwiftUI

/// The kit's own words, from its String Catalog.
enum Words {
    // MARK: Status

    static var calling: Text {
        Text("Calling…", bundle: #bundle, comment: "Call status: the person's call is on its way, not ringing yet.")
    }

    static var ringing: Text {
        Text("Ringing…", bundle: #bundle, comment: "Call status: the person's call rings at the other end.")
    }

    static var incomingVoiceCall: Text {
        Text("Incoming voice call", bundle: #bundle, comment: "Call status: a voice call to the person rings here.")
    }

    static var incomingVideoCall: Text {
        Text("Incoming video call", bundle: #bundle, comment: "Call status: a video call to the person rings here.")
    }

    static var connecting: Text {
        Text("Connecting…", bundle: #bundle, comment: "Call status: answered, and setting up.")
    }

    static var stillConnecting: Text {
        Text(
            "Still connecting…",
            bundle: #bundle,
            comment: "Call status: answered a while ago, and still setting up."
        )
    }

    static var reconnecting: Text {
        Text(
            "Reconnecting…",
            bundle: #bundle,
            comment: "Call status: the call lost its connection, and is getting it back."
        )
    }

    static var onHold: Text {
        Text("On hold", bundle: #bundle, comment: "Call status: the call is on hold, silent both ways.")
    }

    // MARK: Endings

    static var callEnded: Text {
        Text("Call ended", bundle: #bundle, comment: "Call status after a call ends.")
    }

    /// "Call ended · 4:32".
    static func callEnded(lasting duration: Duration) -> Text {
        let time = clockTime(duration)
        return Text(
            "Call ended · \(time)",
            bundle: #bundle,
            comment: "Call status after a call the person talked on ends. The argument is how long it lasted, as 4:32."
        )
    }

    static var callDropped: Text {
        Text(
            "Call dropped",
            bundle: #bundle,
            comment: "Call status: the call lost its connection and didn't get it back."
        )
    }

    static var callDeclined: Text {
        Text("Call declined", bundle: #bundle, comment: "Call status: the call was declined.")
    }

    static var onAnotherCall: Text {
        Text(
            "On another call",
            bundle: #bundle,
            comment: "Call status: the person called was busy on another call."
        )
    }

    static var missedCall: Text {
        Text("Missed call", bundle: #bundle, comment: "Call status: a call to the person that nobody answered.")
    }

    static var noAnswer: Text {
        Text("No answer", bundle: #bundle, comment: "Call status: the person called didn't answer.")
    }

    static var couldNotConnect: Text {
        Text("Couldn't connect", bundle: #bundle, comment: "Call status: the call was answered but didn't connect.")
    }

    static var callFailed: Text {
        Text("Call failed", bundle: #bundle, comment: "Call status: something went wrong, and the call ended.")
    }

    static var answeredElsewhere: Text {
        Text(
            "Answered on another device",
            bundle: #bundle,
            comment: "Call status: the person answered the call on another of their devices."
        )
    }

    static var declinedElsewhere: Text {
        Text(
            "Declined on another device",
            bundle: #bundle,
            comment: "Call status: the person declined the call on another of their devices."
        )
    }

    // MARK: People

    /// The name a call shows for someone the app doesn't know, whose call carries no phone number or email address.
    static var unknownName: String {
        String(
            localized: "Unknown",
            bundle: #bundle,
            comment: """
                The name a call shows for someone the app doesn't know, whose call carries no phone number or email \
                address.
                """
        )
    }

    // MARK: Formats

    /// A length of time as a clock shows it: "4:32", or "1:01:00" from an hour.
    static func clockTime(_ duration: Duration) -> String {
        let pattern: Duration.TimeFormatStyle.Pattern = duration >= .seconds(3_600) ? .hourMinuteSecond : .minuteSecond
        return max(duration, .zero).formatted(.time(pattern: pattern))
    }
}
