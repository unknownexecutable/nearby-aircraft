public enum Compass {
    package static let abbreviations = ["N", "NE", "E", "SE", "S", "SW", "W", "NW"]

    public static func abbreviation(for heading: Degrees) -> String {
        abbreviations[Int((compassDegrees(heading) / 45).rounded()) % 8]
    }
}
