import FoundationModels

/// How a model should write one response.
///
/// The defaults leave every choice to the model. For corrections and extraction, where the same prompt should give
/// the same response, use ``Sampling/greedy``.
///
/// Each option has a range, given with it. A request with an option outside its range fails with
/// ``AIError/unsupportedRequest`` before the model is asked, since asking again can't help.
public struct ResponseOptions: Sendable, Hashable {
    /// How the model picks each token of the response.
    public var sampling: Sampling
    /// How adventurous the response is, from 0 up: lower values keep it focused and predictable, higher values make
    /// it more varied. Nil leaves it to the model.
    public var temperature: Double?
    /// The most tokens the response may have, 1 or more, or nil to leave it to the model. A response that reaches the
    /// limit stops early, so leave room.
    public var maximumTokens: Int?

    /// Options for one response.
    ///
    /// - Parameters:
    ///   - sampling: How the model picks each token.
    ///   - temperature: How adventurous the response is, from 0 up, or nil to leave it to the model.
    ///   - maximumTokens: The most tokens the response may have, 1 or more, or nil to leave it to the model.
    public init(sampling: Sampling = .automatic, temperature: Double? = nil, maximumTokens: Int? = nil) {
        self.sampling = sampling
        self.temperature = temperature
        self.maximumTokens = maximumTokens
    }

    /// How a model picks each token of a response.
    public struct Sampling: Sendable, Hashable {
        fileprivate let kind: SamplingKind

        /// The model's own choice.
        public static let automatic = Sampling(kind: .automatic)

        /// Always the most likely token, so the same prompt gives the same response.
        public static let greedy = Sampling(kind: .greedy)

        /// A random pick from the `top` most likely tokens.
        ///
        /// - Parameters:
        ///   - top: How many of the most likely tokens to pick from, 1 or more.
        ///   - seed: A seed for the random picks, so the same seed repeats them, or nil for new picks each time.
        /// - Returns: The sampling.
        public static func random(top: Int, seed: UInt64? = nil) -> Sampling {
            Sampling(kind: .top(top, seed: seed))
        }

        /// A random pick from the most likely tokens whose probabilities add up to `probabilityThreshold`.
        ///
        /// - Parameters:
        ///   - probabilityThreshold: How much of the probability the tokens to pick from cover, from 0 to 1.
        ///   - seed: A seed for the random picks, so the same seed repeats them, or nil for new picks each time.
        /// - Returns: The sampling.
        public static func random(probabilityThreshold: Double, seed: UInt64? = nil) -> Sampling {
            Sampling(kind: .probabilityThreshold(probabilityThreshold, seed: seed))
        }
    }
}

extension ResponseOptions {
    /// Throws ``AIError/unsupportedRequest`` when an option is outside its range.
    ///
    /// Every session calls it before asking its model. The framework would otherwise fail such a request in a way
    /// that looks worth retrying, quietly read a limit below 1 as no limit at all, or, for a value that isn't a number,
    /// stop the process.
    func validate() throws(AIError) {
        if let temperature, !(temperature.isFinite && temperature >= 0) {
            throw .unsupportedRequest
        }
        if let maximumTokens, maximumTokens < 1 {
            throw .unsupportedRequest
        }
        switch sampling.kind {
        case .automatic, .greedy:
            break
        case .top(let top, _):
            if top < 1 {
                throw .unsupportedRequest
            }
        case .probabilityThreshold(let threshold, _):
            if !(0...1).contains(threshold) {
                throw .unsupportedRequest
            }
        }
    }
}

/// The ways a ``ResponseOptions/Sampling`` can pick tokens.
private enum SamplingKind: Hashable {
    case automatic
    case greedy
    case top(Int, seed: UInt64?)
    case probabilityThreshold(Double, seed: UInt64?)
}

extension GenerationOptions {
    /// The framework's options for `options`.
    init(_ options: ResponseOptions) {
        self.init(
            samplingMode: SamplingMode(options.sampling),
            temperature: options.temperature,
            maximumResponseTokens: options.maximumTokens
        )
    }
}

extension GenerationOptions.SamplingMode {
    /// The framework's sampling mode for `sampling`, or nil for ``ResponseOptions/Sampling/automatic``.
    init?(_ sampling: ResponseOptions.Sampling) {
        switch sampling.kind {
        case .automatic:
            return nil
        case .greedy:
            self = .greedy
        case .top(let top, let seed):
            self = .random(top: top, seed: seed)
        case .probabilityThreshold(let threshold, let seed):
            self = .random(probabilityThreshold: threshold, seed: seed)
        }
    }
}
