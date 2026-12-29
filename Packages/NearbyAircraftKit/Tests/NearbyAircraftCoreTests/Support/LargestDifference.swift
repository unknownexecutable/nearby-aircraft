@testable import NearbyAircraftCore

/// The largest difference between computed and expected numbers, and where it occurred.
///
/// A single expectation about thousands of numbers keeps a test fast and its failure readable.
struct LargestDifference: CustomStringConvertible {
    private(set) var value = 0.0
    private var context = ""

    init() {}

    mutating func add(_ actual: Double, _ expected: Double, _ context: @autoclosure () -> String) {
        let difference = abs(actual - expected)
        // A difference that is not a number has to fail as well.
        guard !(difference <= value) else { return }
        value = difference.isNaN ? .infinity : difference
        self.context = context()
    }

    mutating func add(_ actual: LocalPoint, _ expected: LocalPoint, _ context: @autoclosure () -> String) {
        add(actual.x, expected.x, context())
        add(actual.y, expected.y, context())
    }

    var description: String { "\(value) in \(context)" }
}
