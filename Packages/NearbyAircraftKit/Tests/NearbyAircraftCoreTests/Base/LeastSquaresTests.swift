import Testing

@testable import NearbyAircraftCore

@Suite("Least squares")
struct LeastSquaresTests {
    @Test("find the line that is closest to all points")
    func findsLine() throws {
        var equations = LeastSquares(unknownCount: 2)
        for (x, y) in [(0.0, 1.0), (1, 3), (2, 5), (3, 7)] { equations.add([1, x], equals: y, weight: 1) }
        let line = try #require(equations.solution)
        #expect(abs(line[0] - 1) < 1e-9)
        #expect(abs(line[1] - 2) < 1e-9)
        // A point that counts three times as much is closer to the line.
        equations.add([1, 4], equals: 13, weight: 3)
        let new = try #require(equations.solution)
        #expect(abs(new[0] + 4 * new[1] - 13) < 1.1)
    }

    @Test("know how accurate the result is")
    func estimatesDeviation() {
        var equations = LeastSquares(unknownCount: 1)
        for _ in 0..<25 { equations.add([1], equals: 3, weight: 1) }
        // The mean of 25 values varies by a fifth of a single one.
        #expect(abs(equations.deviation(of: [1]) - 0.2) < 1e-9)
    }

    @Test("need as many different equations as there are unknowns")
    func needsEquations() {
        var equations = LeastSquares(unknownCount: 2)
        #expect(equations.solution == nil)
        for _ in 0..<5 { equations.add([1, 2], equals: 3, weight: 1) }
        #expect(equations.solution == nil)
        #expect(equations.deviation(of: [1, 0]) == .infinity)
        equations.add([1, 0], equals: 1, weight: 1)
        #expect(equations.solution?.map { ($0 * 1e9).rounded() / 1e9 } == [1, 1])
    }
}
