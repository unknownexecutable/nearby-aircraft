public enum Compass {
    package static let abbreviations = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    public static func abbreviation(for heading: Degrees) -> String { abbreviations[octant(of: heading)] }

    /// Returns 0 for north, 1 for northeast, and so on.
    public static func octant(of heading: Degrees) -> Int { Int((compassDegrees(heading) / 45).rounded()) % 8 }
}
