import NamusKitCore
import NamusKitTrust
import Testing

/// A graph of who knows whom gives the fewest steps from one person to another, within a bound, and the contacts two
/// people share.
struct TrustGraphTests {
    static let you = PersonID.sample("you")
    static let ann = PersonID.sample("ann")
    static let bob = PersonID.sample("bob")
    static let cyd = PersonID.sample("cyd")
    static let dee = PersonID.sample("dee")
    static let eve = PersonID.sample("eve")
    static let fay = PersonID.sample("fay")

    /// You, who know Ann and Bob; Ann knows Cyd and you, and Bob knows Cyd; Cyd knows Dee, and Dee knows Eve. Fay
    /// knows you, but you don't know her.
    static let graph = TrustGraph(edges: [
        you: [ann, bob],
        ann: [cyd, you],
        bob: [cyd],
        cyd: [dee],
        dee: [eve],
        fay: [you]
    ])

    @Test("A person is no steps from themself, a contact one, and a contact's contact two")
    func distancesOnASampleGraph() {
        #expect(Self.graph.distance(from: Self.you, to: Self.you) == 0)
        #expect(Self.graph.distance(from: Self.you, to: Self.ann) == 1)
        #expect(Self.graph.distance(from: Self.you, to: Self.cyd) == 2)
        #expect(Self.graph.distance(from: Self.you, to: Self.dee, maximum: 10) == 3)
        #expect(Self.graph.distance(from: Self.you, to: Self.eve, maximum: 10) == 4)
    }

    @Test("The bound stops a longer path: 2 steps by default")
    func boundStopsALongerPath() {
        #expect(Self.graph.distance(from: Self.you, to: Self.dee) == nil)
        #expect(Self.graph.distance(from: Self.you, to: Self.dee, maximum: 2) == nil)
        #expect(Self.graph.distance(from: Self.you, to: Self.dee, maximum: 3) == 3)
        #expect(Self.graph.distance(from: Self.you, to: Self.ann, maximum: 0) == nil)
        #expect(Self.graph.distance(from: Self.you, to: Self.you, maximum: 0) == 0)
    }

    @Test("A negative bound reaches no one, not even the person themself")
    func negativeBoundReachesNoOne() {
        #expect(Self.graph.distance(from: Self.you, to: Self.you, maximum: -1) == nil)
    }

    @Test("Steps follow who knows whom: someone who knows you isn't within your reach unless you know them")
    func stepsFollowTheEdges() {
        #expect(Self.graph.distance(from: Self.you, to: Self.fay, maximum: 10) == nil)
        #expect(Self.graph.distance(from: Self.fay, to: Self.you) == 1)
        #expect(Self.graph.distance(from: Self.fay, to: Self.ann) == 2)
    }

    @Test("Someone the graph doesn't hold is reached by no one, and reaches no one")
    func strangerUnreached() {
        let stranger = PersonID.sample("stranger")
        #expect(Self.graph.distance(from: Self.you, to: stranger, maximum: 10) == nil)
        #expect(Self.graph.distance(from: stranger, to: Self.you, maximum: 10) == nil)
    }

    @Test("A loop in who knows whom doesn't stop the search or shorten a path")
    func loopsDontShortenPaths() {
        // Ann knows you back, so her way to Bob goes through you.
        #expect(Self.graph.distance(from: Self.ann, to: Self.bob) == 2)
    }

    @Test("Two people share the contacts both know, other than each other")
    func sharedNeighbors() {
        #expect(Self.graph.sharedNeighbors(of: Self.ann, and: Self.bob) == 1)
        #expect(Self.graph.sharedNeighbors(of: Self.you, and: Self.fay) == 0)
        #expect(Self.graph.sharedNeighbors(of: Self.you, and: PersonID.sample("stranger")) == 0)
    }

    @Test("Shared contacts leave out the two people themselves")
    func sharedNeighborsLeaveOutThePair() {
        let graph = TrustGraph(edges: [
            Self.ann: [Self.bob, Self.cyd, Self.ann],
            Self.bob: [Self.ann, Self.cyd, Self.bob]
        ])
        #expect(graph.sharedNeighbors(of: Self.ann, and: Self.bob) == 1)
    }
}
