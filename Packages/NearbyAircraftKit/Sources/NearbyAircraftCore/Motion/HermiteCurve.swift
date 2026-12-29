/// A curve between two values with given slopes at both ends, for a parameter from 0 to 1.
struct HermiteCurve {
    let start: Double
    let startSlope: Double
    let end: Double
    let endSlope: Double

    init(from start: Double, _ startSlope: Double, to end: Double, _ endSlope: Double) {
        (self.start, self.startSlope, self.end, self.endSlope) = (start, startSlope, end, endSlope)
    }

    func value(at t: Double) -> Double {
        let t2 = t * t
        let t3 = t2 * t
        return start * (2 * t3 - 3 * t2 + 1) + startSlope * (t3 - 2 * t2 + t) + end * (3 * t2 - 2 * t3)
            + endSlope * (t3 - t2)
    }

    func slope(at t: Double) -> Double {
        let t2 = t * t
        return start * (6 * t2 - 6 * t) + startSlope * (3 * t2 - 4 * t + 1) + end * (6 * t - 6 * t2)
            + endSlope * (3 * t2 - 2 * t)
    }
}
