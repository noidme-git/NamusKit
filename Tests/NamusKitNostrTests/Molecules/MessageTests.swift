import Foundation
@testable import NamusKitNostr
import Testing

struct MessageTests {
    // MARK: - From relays

    @Test func readsAnEventForASubscription() throws {
        let event = try makeEvent()
        let message = try RelayMessage(parsing: #"["EVENT","sub",\#(event.jsonText)]"#)
        #expect(message == .event(subscriptionID: "sub", event))
    }

    @Test func refusesAnEventThatIsntAuthentic() throws {
        let event = try makeEvent("hello")
        let changed = event.jsonText.replacingOccurrences(of: #""hello""#, with: #""bye""#)
        #expect(throws: NostrError.invalidEventID) {
            try RelayMessage(parsing: #"["EVENT","sub",\#(changed)]"#)
        }
    }

    @Test func readsTheRelaysAnswers() throws {
        let id = try makeEvent().id.hexEncodedString()

        #expect(try RelayMessage(parsing: #"["OK","\#(id)",true,""]"#)
            == .eventResult(eventID: try Event.ID(hexEncoded: id), isAccepted: true, reason: RelayReason("")))
        #expect(try RelayMessage(parsing: #"["OK","\#(id)",false,"rate-limited: slow down"]"#)
            == .eventResult(
                eventID: try Event.ID(hexEncoded: id),
                isAccepted: false,
                reason: RelayReason("rate-limited: slow down")
            ))
        // The message is required, but some relays leave it out.
        #expect(try RelayMessage(parsing: #"["OK","\#(id)",true]"#)
            == .eventResult(eventID: try Event.ID(hexEncoded: id), isAccepted: true, reason: RelayReason("")))
    }

    @Test func readsTheOtherMessages() throws {
        #expect(try RelayMessage(parsing: #"["EOSE","sub"]"#) == .endOfStoredEvents(subscriptionID: "sub"))
        #expect(try RelayMessage(parsing: #"["CLOSED","sub","error: shutting down"]"#)
            == .closed(subscriptionID: "sub", reason: RelayReason("error: shutting down")))
        #expect(try RelayMessage(parsing: #"["CLOSED","sub"]"#)
            == .closed(subscriptionID: "sub", reason: RelayReason("")))
        #expect(try RelayMessage(parsing: #"["NOTICE","be nice"]"#) == .notice("be nice"))
        #expect(try RelayMessage(parsing: #"["AUTH","challenge-1"]"#) == .challenge("challenge-1"))
    }

    @Test func aTypeItDoesntReadIsUnsupported() {
        #expect(throws: NostrError.unsupportedMessage(type: "NEG-MSG")) {
            try RelayMessage(parsing: #"["NEG-MSG","sub","6100"]"#)
        }
        #expect(throws: NostrError.unsupportedMessage(type: "NEG-OPEN")) {
            try ClientMessage(parsing: #"["NEG-OPEN","sub",{},"6100"]"#)
        }
    }

    @Test func readsACountAsNIP45Writes() throws {
        #expect(try RelayMessage(parsing: #"["COUNT","sub",{"count":5}]"#)
            == .count(subscriptionID: "sub", CountResult(count: 5, isApproximate: false)))
        #expect(try RelayMessage(parsing: #"["COUNT","sub",{"count":93412452,"approximate":true}]"#)
            == .count(subscriptionID: "sub", CountResult(count: 93_412_452, isApproximate: true)))
        #expect(try RelayMessage(parsing: #"["COUNT","sub",{"count":0,"approximate":false}]"#)
            == .count(subscriptionID: "sub", CountResult(count: 0, isApproximate: false)))
        // A relay may add fields of its own, such as NIP-45's `hll`, which a count doesn't need.
        #expect(try RelayMessage(parsing: #"["COUNT","sub",{"count":7,"hll":"0a1b"}]"#)
            == .count(subscriptionID: "sub", CountResult(count: 7, isApproximate: false)))
    }

    @Test(arguments: [
        #"["COUNT","sub"]"#,
        #"["COUNT","sub",{}]"#,
        #"["COUNT","sub",{"count":-1}]"#,
        #"["COUNT","sub",{"count":1.5}]"#,
        #"["COUNT","sub",{"count":"5"}]"#,
        #"["COUNT","sub",{"count":1,"approximate":"yes"}]"#,
        #"["COUNT","sub",5]"#,
        #"["COUNT",1,{"count":1}]"#,
        #"["COUNT","sub",{"count":1},{"count":2}]"#
    ])
    func refusesWhatIsntACount(text: String) {
        #expect(throws: NostrError.malformedMessage) {
            try RelayMessage(parsing: text)
        }
    }

    @Test(arguments: [
        "",
        "not json",
        "{}",
        "[]",
        "[1]",
        #"["EOSE"]"#,
        #"["EOSE",1]"#,
        #"["EOSE","a","b"]"#,
        #"["OK","abc",true,""]"#,
        #"["OK","eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b","yes",""]"#,
        #"["OK","eeaf6019d3539958822e623fa80fea5459003a6d9bfbf79014b01fd9bb11d46b"]"#,
        #"["NOTICE"]"#,
        #"["AUTH",""]"#,
        #"["EVENT","sub"]"#
    ])
    func refusesWhatIsntARelayMessage(text: String) {
        #expect(throws: NostrError.malformedMessage) {
            try RelayMessage(parsing: text)
        }
    }

    @Test func relayMessagesReadBackWhatTheyWrite() throws {
        let event = try makeEvent()
        let messages: [RelayMessage] = [
            .event(subscriptionID: "sub", event),
            .eventResult(eventID: event.id, isAccepted: false, reason: RelayReason("blocked: no")),
            .endOfStoredEvents(subscriptionID: "sub"),
            .closed(subscriptionID: "sub", reason: RelayReason("auth-required: log in")),
            .notice("hello \"there\""),
            .challenge("challenge"),
            .count(subscriptionID: "sub", CountResult(count: 12, isApproximate: false)),
            .count(subscriptionID: "sub", CountResult(count: 1_000_000, isApproximate: true))
        ]
        for message in messages {
            #expect(try RelayMessage(parsing: message.encoded()) == message)
        }
    }

    // MARK: - From clients

    @Test func writesClientMessagesAsNIP01Describes() throws {
        #expect(ClientMessage.request(subscriptionID: "sub", filters: [Filter(kinds: [.textNote])]).encoded()
            == #"["REQ","sub",{"kinds":[1]}]"#)
        #expect(ClientMessage.close(subscriptionID: "sub").encoded() == #"["CLOSE","sub"]"#)
        let event = try makeEvent()
        #expect(ClientMessage.event(event).encoded() == #"["EVENT",\#(event.jsonText)]"#)
        #expect(ClientMessage.challengeResponse(event).encoded() == #"["AUTH",\#(event.jsonText)]"#)
        #expect(ClientMessage.count(subscriptionID: "sub", filters: [Filter(kinds: [.textNote])]).encoded()
            == #"["COUNT","sub",{"kinds":[1]}]"#)
    }

    @Test func writesACountsAnswerAsNIP45Describes() {
        #expect(RelayMessage.count(subscriptionID: "sub", CountResult(count: 5, isApproximate: false)).encoded()
            == #"["COUNT","sub",{"count":5}]"#)
        #expect(RelayMessage.count(subscriptionID: "sub", CountResult(count: 5, isApproximate: true)).encoded()
            == #"["COUNT","sub",{"approximate":true,"count":5}]"#)
    }

    @Test func clientMessagesReadBackWhatTheyWrite() throws {
        let event = try makeEvent()
        let messages: [ClientMessage] = [
            .event(event),
            .request(subscriptionID: "sub", filters: [Filter(kinds: [.textNote]), Filter(authors: [bob.publicKey])]),
            .close(subscriptionID: "sub"),
            .challengeResponse(event),
            .count(subscriptionID: "sub", filters: [Filter(kinds: [.reaction]), Filter(authors: [alice.publicKey])])
        ]
        for message in messages {
            #expect(try ClientMessage(parsing: message.encoded()) == message)
        }
    }

    @Test func aRequestNeedsAFilterAndAValidID() {
        #expect(throws: NostrError.malformedMessage) {
            try ClientMessage(parsing: #"["REQ","sub"]"#)
        }
        #expect(throws: NostrError.invalidSubscriptionID) {
            try ClientMessage(parsing: #"["REQ","",{}]"#)
        }
        #expect(throws: NostrError.invalidSubscriptionID) {
            try ClientMessage(parsing: #"["REQ","\#(String(repeating: "x", count: 65))",{}]"#)
        }
        #expect(throws: NostrError.malformedFilter) {
            try ClientMessage(parsing: #"["REQ","sub",{"kinds":"all"}]"#)
        }
    }

    @Test func aCountNeedsAFilterAndAValidID() {
        #expect(throws: NostrError.malformedMessage) {
            try ClientMessage(parsing: #"["COUNT","sub"]"#)
        }
        #expect(throws: NostrError.invalidSubscriptionID) {
            try ClientMessage(parsing: #"["COUNT","",{}]"#)
        }
        #expect(throws: NostrError.malformedFilter) {
            try ClientMessage(parsing: #"["COUNT","sub",{"since":"yesterday"}]"#)
        }
    }

    @Test func aCloseNeedsAValidID() {
        #expect(throws: NostrError.invalidSubscriptionID) {
            try ClientMessage(parsing: #"["CLOSE",""]"#)
        }
        #expect(throws: NostrError.invalidSubscriptionID) {
            try ClientMessage(parsing: #"["CLOSE","\#(String(repeating: "x", count: 65))"]"#)
        }
    }

    // MARK: - Reasons

    @Test(arguments: [
        ("duplicate: already have it", RelayReason.Code.duplicate),
        ("pow: difficulty 25 needed", .proofOfWork),
        ("blocked: you are banned", .blocked),
        ("rate-limited: slow down", .rateLimited),
        ("invalid: event creation date is too far off", .invalid),
        ("restricted: members only", .restricted),
        ("mute: not shown", .muted),
        ("error: could not connect to the database", .error),
        ("auth-required: log in first", .credentialRequired),
        ("unsupported: filter", .unsupported),
        ("  Rate-Limited : slow down", .rateLimited)
    ])
    func readsTheCodeAReasonStartsWith(message: String, code: RelayReason.Code) {
        let reason = RelayReason(message)
        #expect(reason.code == code)
        #expect(reason.message == message)
        #expect(reason.description == code.rawValue)
    }

    @Test(arguments: ["", "slow down", "later: maybe", "rate-limited slow down"])
    func aReasonWithoutAKnownCodeHasNone(message: String) {
        #expect(RelayReason(message).code == nil)
        #expect(RelayReason(message).description == "no code")
    }
}
