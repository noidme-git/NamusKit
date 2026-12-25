import Foundation

/// What a relay says about itself in its information document (NIP-11): its name, the NIPs it supports, its software,
/// and its limits, with the time its clock showed as it answered.
///
/// ``RelayInformationFetcher`` reads it from a relay. Every field a relay leaves out, or gives in a form that can't be
/// read, is left empty: `nil`, no NIPs, or for a limit the fallback ``RelayLimits`` gives.
public struct RelayInformation: Sendable, Equatable {
    /// The name the relay gives itself (`name`), or `nil` when it gives none. Text the relay chose: show it as its
    /// name, never as the app's words.
    public var name: String?

    /// The numbers of the NIPs the relay says it supports (`supported_nips`), such as 11 and 50.
    public var supportedNIPs: Set<Int>

    /// Where the relay's software comes from (`software`), usually a URL, or `nil` when it doesn't say.
    public var software: String?

    /// The version of the relay's software (`version`), or `nil` when it doesn't say.
    public var version: String?

    /// What the relay accepts, each limit it doesn't publish at its fallback.
    public var limits: RelayLimits

    /// The relay's time as it answered, from the answer's `Date` header, to the second; `nil` without one.
    public var serverDate: Date?

    /// How far the relay's clock is ahead of the device's, behind it when negative: the relay's time less the device's,
    /// to within the second the `Date` header gives and the time the answer took to arrive; `nil` without a `Date`
    /// header. ``RelayInformationFetcher`` works it out as it returns the information, a kept answer's too, so it holds
    /// until someone sets the device's time. Add it to the device's time to date an event as the relay will judge it.
    public var clockOffset: Duration?

    /// Creates the information a relay gives.
    ///
    /// - Parameters:
    ///   - name: The relay's name, if it gives one.
    ///   - supportedNIPs: The NIPs it supports.
    ///   - software: Where its software comes from, if it says.
    ///   - version: Its software's version, if it says.
    ///   - limits: What it accepts; ``RelayLimits/conservative`` by default.
    ///   - serverDate: Its time as it answered, if known.
    ///   - clockOffset: How far its clock is ahead of the device's, if known.
    public init(
        name: String? = nil,
        supportedNIPs: Set<Int> = [],
        software: String? = nil,
        version: String? = nil,
        limits: RelayLimits = .conservative,
        serverDate: Date? = nil,
        clockOffset: Duration? = nil
    ) {
        self.name = name
        self.supportedNIPs = supportedNIPs
        self.software = software
        self.version = version
        self.limits = limits
        self.serverDate = serverDate
        self.clockOffset = clockOffset
    }
}

extension RelayInformation {
    /// The information `document` gives, or `nil` when it isn't a JSON object: then nothing in it can be trusted.
    ///
    /// A field of the wrong type is left empty on its own, as the type describes, and a `limitation` that isn't an
    /// object leaves every limit at its fallback.
    init?(document: Data) {
        guard let read = try? JSONDecoder().decode(InformationDocument.self, from: document) else { return nil }
        self.init(
            name: read.name,
            supportedNIPs: read.supportedNIPs,
            software: read.software,
            version: read.version,
            limits: read.limits
        )
    }
}

/// The fields of an information document the kit reads, each read on its own.
private struct InformationDocument: Decodable {
    let name: String?
    let supportedNIPs: Set<Int>
    let software: String?
    let version: String?
    let limits: RelayLimits

    enum CodingKeys: String, CodingKey {
        case name, software, version, limitation
        case supportedNIPs = "supported_nips"
    }

    init(from decoder: any Decoder) throws {
        let container = try decoder.container(keyedBy: CodingKeys.self)
        name = try? container.decode(String.self, forKey: .name)
        software = try? container.decode(String.self, forKey: .software)
        version = try? container.decode(String.self, forKey: .version)
        limits = (try? container.decode(RelayLimits.self, forKey: .limitation)) ?? .conservative
        let numbers = (try? container.decode([JSONNumber].self, forKey: .supportedNIPs)) ?? []
        supportedNIPs = Set(numbers.compactMap(\.wholeNumber).filter { $0 > 0 })
    }
}

/// One element of a list that should hold numbers: the number, if it is one.
private struct JSONNumber: Decodable {
    let wholeNumber: Int?

    init(from decoder: any Decoder) throws {
        let number = try? decoder.singleValueContainer().decode(Double.self)
        wholeNumber = number.flatMap { Int(exactly: $0) }
    }
}
