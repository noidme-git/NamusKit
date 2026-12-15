/// A smaller input that still fails, found by taking out runs of elements, halving the run length each round, so a
/// failing case is reported small enough to read.
package func minimized<Element>(_ input: [Element], while fails: ([Element]) -> Bool) -> [Element] {
    var current = input
    var length = max(current.count / 2, 1)
    while true {
        var start = 0
        var removed = false
        while start < current.count {
            var candidate = current
            candidate.removeSubrange(start..<min(start + length, current.count))
            if fails(candidate) {
                current = candidate
                removed = true
            } else {
                start += length
            }
        }
        if removed { continue }
        if length == 1 { return current }
        length /= 2
    }
}
