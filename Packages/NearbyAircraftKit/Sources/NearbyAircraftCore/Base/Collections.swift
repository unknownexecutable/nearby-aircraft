extension RandomAccessCollection {
    /// Returns the index of the first element that does not satisfy a condition, with a binary search.
    ///
    /// All elements that satisfy it have to be before all others.
    package func partitionPoint(where isBefore: (Element) -> Bool) -> Index {
        var low = startIndex
        var remaining = count
        while remaining > 0 {
            let half = remaining / 2
            let middle = index(low, offsetBy: half)
            if isBefore(self[middle]) {
                low = index(after: middle)
                remaining -= half + 1
            } else {
                remaining = half
            }
        }
        return low
    }
}
