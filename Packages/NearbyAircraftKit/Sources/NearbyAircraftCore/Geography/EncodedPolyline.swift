/// Decodes lines in Google's encoded polyline format.
///
/// Each number is the difference to the previous one, multiplied by a power of ten, in groups of five bits per character.
enum EncodedPolyline {
    static let maximumPointCount = 20_000

    /// - Returns: The points up to the first invalid character.
    static func decode(_ text: some StringProtocol, decimals: Int) -> [Coordinate] {
        var scale = 1.0
        for _ in 0..<decimals { scale *= 10 }
        var bytes = text.utf8.makeIterator()

        func nextNumber() -> Int? {
            var value = 0
            var shift = 0
            while let byte = bytes.next() {
                guard byte >= 63, byte <= 126, shift <= 25 else { return nil }
                let group = Int(byte) - 63
                value |= (group & 0x1F) << shift
                shift += 5
                let isLast = group & 0x20 == 0
                // The sign is in the lowest bit.
                if isLast { return value & 1 == 1 ? ~(value >> 1) : value >> 1 }
            }
            return nil
        }

        var line: [Coordinate] = []
        var latitude = 0
        var longitude = 0
        while line.count < maximumPointCount, let latitudeStep = nextNumber(), let longitudeStep = nextNumber() {
            latitude &+= latitudeStep
            longitude &+= longitudeStep
            guard
                let point = Coordinate(latitude: Double(latitude) / scale, longitude: Double(longitude) / scale)
            else { break }
            line.append(point)
        }
        return line
    }

    /// Decodes several lines separated by spaces.
    static func decodeAll(_ text: some StringProtocol, decimals: Int) -> [[Coordinate]] {
        text.split(separator: " ").map { decode($0, decimals: decimals) }
    }
}
