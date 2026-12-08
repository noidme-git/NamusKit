import FoundationModels

/// How a model should write one response.
///
/// The defaults leave every choice to the model. For corrections and extraction, where the same prompt should give
/// the same response, use ``Sampling/greedy``.
public struct ResponseOptions: Sendable, Hashable {
    /// How the model picks each token of the response.
    public var sampling: Sampling
    /// How adventurous the response is: lower values keep it focused and predictable, higher values make it more
    /// varied. Nil leaves it to the model.
    public var temperature: Double?
    /// The most tokens the response may have, or nil to leave it to the model. A response that reaches the limit
    /// stops early, so leave room.
    public var maximumResponseTokens: Int?

    /// Options for one response.
    ///
    /// - Parameters:
    ///   - sampling: How the model picks each token.
    ///   - temperature: How adventurous the response is, or nil to leave it to the model.
    ///   - maximumResponseTokens: The most tokens the response may have, or nil to leave it to the model.
    public init(sampling: Sampling = .automatic, temperature: Double? = nil, maximumResponseTokens: Int? = nil) {
        self.sampling = sampling
        self.temperature = temperature
        self.maximumResponseTokens = maximumResponseTokens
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
        ///   - top: How many of the most likely tokens to pick from.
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
            maximumResponseTokens: options.maximumResponseTokens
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
