extension RenderTree {
    /// The work drawing a screen takes, as the limits bound it: the definition's nodes drawn, the rows of its lists,
    /// and the formulas evaluated and their steps.
    package struct Work: Codable, Hashable, Sendable {
        /// The definition's nodes drawn, each row's counted; the renderer's own placeholders and progress aren't.
        package var nodes = 0
        /// The most rows one `ForEach` drew.
        package var mostRows = 0
        /// How many formulas were evaluated.
        package var evaluations = 0
        /// The steps they took together.
        package var steps = 0
        /// The most steps one took.
        package var mostSteps = 0
        /// How many ran out of steps before they had a value.
        package var exhausted = 0

        /// No work.
        package init() {}

        /// The most of each count in this work and `other`'s.
        package func most(_ other: Work) -> Work {
            var most = Work()
            most.nodes = max(nodes, other.nodes)
            most.mostRows = max(mostRows, other.mostRows)
            most.evaluations = max(evaluations, other.evaluations)
            most.steps = max(steps, other.steps)
            most.mostSteps = max(mostSteps, other.mostSteps)
            most.exhausted = max(exhausted, other.exhausted)
            return most
        }
    }
}
