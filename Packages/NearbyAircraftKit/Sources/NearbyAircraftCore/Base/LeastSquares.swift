/// Finds the values of a few unknowns with which many equations fit best.
struct LeastSquares {
    private let unknownCount: Int
    /// The normal equations. The matrix is symmetric, and its rows follow each other.
    private var matrix: [Double]
    private var vector: [Double]

    init(unknownCount: Int) {
        self.unknownCount = unknownCount
        matrix = Array(repeating: 0, count: unknownCount * unknownCount)
        vector = Array(repeating: 0, count: unknownCount)
    }

    /// Adds the equation that the sum of all products of a factor and its unknown has a value.
    mutating func add(_ factors: [Double], equals value: Double, weight: Double) {
        for row in 0..<unknownCount {
            let factor = weight * factors[row]
            vector[row] += factor * value
            for column in 0..<unknownCount { matrix[row * unknownCount + column] += factor * factors[column] }
        }
    }

    /// `nil` if the equations do not determine all unknowns.
    var solution: [Double]? { solve(for: vector) }

    /// Returns how much the sum of the products of the factors and the unknowns varies if the values of the equations vary by 1.
    /// Without enough equations, it is infinite.
    func deviation(of factors: [Double]) -> Double {
        guard let solution = solve(for: factors) else { return .infinity }
        return zip(factors, solution).reduce(0) { $0 + $1.0 * $1.1 }.squareRoot()
    }

    /// Splits the matrix into a triangular one and its transpose (Cholesky).
    private func solve(for right: [Double]) -> [Double]? {
        var triangle = matrix
        func index(_ row: Int, _ column: Int) -> Int { row * unknownCount + column }
        for column in 0..<unknownCount {
            for row in column..<unknownCount {
                var sum = matrix[index(row, column)]
                for other in 0..<column { sum -= triangle[index(row, other)] * triangle[index(column, other)] }
                if row == column {
                    guard sum > 1e-12 * matrix[index(row, row)] else { return nil }
                    triangle[index(row, row)] = sum.squareRoot()
                } else {
                    triangle[index(row, column)] = sum / triangle[index(column, column)]
                }
            }
        }
        var solution = right
        for row in 0..<unknownCount {
            for other in 0..<row { solution[row] -= triangle[index(row, other)] * solution[other] }
            solution[row] /= triangle[index(row, row)]
        }
        for row in (0..<unknownCount).reversed() {
            for other in (row + 1)..<unknownCount { solution[row] -= triangle[index(other, row)] * solution[other] }
            solution[row] /= triangle[index(row, row)]
        }
        return solution
    }
}
