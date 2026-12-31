import Foundation

/// Letters made of lines, as the vector displays of radar scopes draw them.
struct StrokeFont: Sendable, Hashable {
    private struct Glyph: Sendable {
        let width: Double
        let elements: [LineDrawing.Element]
    }

    /// Of a capital letter.
    let height: Double
    /// Below 1, the letters are narrower than usual.
    let widthScale: Double
    let lineWidth: Double

    init(height: Double, widthScale: Double = 0.84, lineWidth: Double) {
        self.height = height
        self.widthScale = widthScale
        self.lineWidth = lineWidth
    }

    private static let spaceWidth = 3.2
    private static let glyphs = outlines.mapValues { Glyph(width: $0.width, elements: elements(ofPath: $0.path)) }

    /// Between two letters, for letters with a height of 10. Narrow letters stand closer to each other.
    private var gap: Double { 2.3 * (0.45 + 0.55 * widthScale) }

    /// Returns a text in capital letters without accents and apostrophes, or `nil` if the font does not have all characters.
    static func supported(_ text: String) -> String? {
        // Replaces letters such as ł and æ as well, which are not accented letters.
        let ascii = text.applyingTransform(StringTransform("Latin-ASCII"), reverse: false) ?? text
        let text = ascii.uppercased().filter { $0 != "'" }
        return text.allSatisfy { $0 == " " || glyphs[$0] != nil } ? text : nil
    }

    func width(of text: String) -> Double {
        guard !text.isEmpty else { return 0 }
        let widths = text.uppercased().map { (Self.glyphs[$0]?.width ?? Self.spaceWidth) * widthScale }
        return (widths.reduce(0, +) + gap * Double(widths.count - 1)) * height / 10
    }

    /// Returns the same font with letters so narrow that a text is not wider than given.
    func fitting(_ text: String, into width: Double) -> StrokeFont {
        let factor = width / max(1, self.width(of: text))
        return factor < 1 ? StrokeFont(height: height, widthScale: widthScale * factor, lineWidth: lineWidth) : self
    }

    /// Returns the lines of a text. Characters that the font does not have leave a gap.
    ///
    /// - Parameter origin: The top left corner of the text.
    func elements(of text: String, at origin: CGPoint) -> [LineDrawing.Element] {
        let scale = height / 10
        var x = origin.x
        return text.uppercased().flatMap { character -> [LineDrawing.Element] in
            let glyph = Self.glyphs[character]
            defer { x += ((glyph?.width ?? Self.spaceWidth) * widthScale + gap) * scale }
            return glyph?.elements.map { element in
                element.mapPoints { CGPoint(x: x + $0.x * scale * widthScale, y: origin.y + $0.y * scale) }
            } ?? []
        }
    }

    // MARK: Outlines

    /// Reads a path in the notation of SVG, which consists of a letter for each command and its coordinates.
    static func elements(ofPath path: String) -> [LineDrawing.Element] {
        var elements: [LineDrawing.Element] = []
        var position = CGPoint.zero
        for match in path.matches(of: /([MLHVCZ])([^MLHVCZ]*)/) {
            let numbers = match.2.matches(of: /-?\d*\.?\d+/).compactMap { Double($0.0) }
            func point(_ index: Int) -> CGPoint { CGPoint(x: numbers[index], y: numbers[index + 1]) }
            switch match.1 {
            case "M", "L":
                for index in stride(from: 0, to: numbers.count, by: 2) {
                    position = point(index)
                    elements.append(match.1 == "M" && index == 0 ? .move(position) : .line(position))
                }
            case "H", "V":
                position =
                    match.1 == "H" ? CGPoint(x: numbers[0], y: position.y) : CGPoint(x: position.x, y: numbers[0])
                elements.append(.line(position))
            case "C":
                for index in stride(from: 0, to: numbers.count, by: 6) {
                    position = point(index + 4)
                    elements.append(.curve(position, control1: point(index), control2: point(index + 2)))
                }
            default: elements.append(.close)
            }
        }
        return elements
    }

    /// The width of each character and its lines, in a box with a height of 10.
    private static let outlines: [Character: (width: Double, path: String)] = [
        "A": (6.2, "M0 10L3.1 0L6.2 10M1.15 6.7H5.05"),
        "B": (
            5.4,
            "M0 0V10H3.1C4.7 10 5.4 8.9 5.4 7.4"
                + "C5.4 5.9 4.6 4.9 3.1 4.9H0M3 4.9C4.4 4.9 5 3.9 5 2.5C5 1 4.3 0 2.9 0H0"
        ),
        "C": (5.5, "M5.5 2.4C5.1 .9 4.2 0 2.9 0C1 0 0 1.4 0 3.5V6.5C0 8.6 1 10 2.9 10C4.2 10 5.1 9.1 5.5 7.6"),
        "D": (5.6, "M0 0V10H2.3C4.5 10 5.6 8.6 5.6 6.4V3.6C5.6 1.4 4.5 0 2.3 0Z"),
        "E": (4.7, "M4.7 0H0V10H4.7M0 4.9H4"),
        "F": (4.6, "M4.6 0H0V10M0 4.9H3.9"),
        "G": (5.6, "M5.4 2.3C5 .8 4.2 0 2.9 0C1 0 0 1.4 0 3.5V6.5C0 8.6 1 10 2.9 10C4.7 10 5.6 8.8 5.6 7V5.5H3.2"),
        "H": (5.4, "M0 0V10M5.4 0V10M0 4.9H5.4"),
        "I": (0, "M0 0V10"),
        "J": (4, "M4 0V7.1C4 9 3.3 10 1.9 10C.7 10 0 9.2 0 7.8"),
        "K": (5.3, "M0 0V10M5.1 0L0 6.1M1.9 3.9L5.3 10"),
        "L": (4.6, "M0 0V10H4.6"),
        "M": (6.8, "M0 10V0L3.4 6.6L6.8 0V10"),
        "N": (5.5, "M0 10V0L5.5 10V0"),
        "O": (6, "M3 0C5 0 6 1.4 6 3.5V6.5C6 8.6 5 10 3 10C1 10 0 8.6 0 6.5V3.5C0 1.4 1 0 3 0Z"),
        "P": (5.3, "M0 10V0H2.9C4.6 0 5.3 1.1 5.3 2.8C5.3 4.5 4.6 5.6 2.9 5.6H0"),
        "Q": (6, "M3 0C5 0 6 1.4 6 3.5V6.5C6 8.6 5 10 3 10C1 10 0 8.6 0 6.5V3.5C0 1.4 1 0 3 0ZM3.7 7.5L6.2 10.6"),
        "R": (5.4, "M0 10V0H2.9C4.6 0 5.3 1.1 5.3 2.8C5.3 4.5 4.6 5.6 2.9 5.6H0M2.9 5.6L5.4 10"),
        "S": (
            5.2,
            "M4.9 2C4.6 .7 3.8 0 2.6 0C1.1 0 .2 1 .2 2.5C.2 4 1.2 4.5 2.6 4.9"
                + "C4.2 5.3 5.2 5.9 5.2 7.5C5.2 9.1 4.1 10 2.6 10C1.2 10 .3 9.2 0 7.8"
        ),
        "T": (5.6, "M0 0H5.6M2.8 0V10"),
        "U": (5.4, "M0 0V6.7C0 8.9 1 10 2.7 10C4.4 10 5.4 8.9 5.4 6.7V0"),
        "V": (6, "M0 0L3 10L6 0"),
        "W": (8.2, "M0 0L2 10L4.1 1L6.2 10L8.2 0"),
        "X": (5.4, "M0 0L5.4 10M5.4 0L0 10"),
        "Y": (5.6, "M0 0L2.8 5.2L5.6 0M2.8 5.2V10"),
        "Z": (5.2, "M.1 0H5.1L0 10H5.2"),
        "0": (5, "M2.5 0C4.1 0 5 1.5 5 3.7V6.3C5 8.5 4.1 10 2.5 10C.9 10 0 8.5 0 6.3V3.7C0 1.5 .9 0 2.5 0Z"),
        "1": (2.2, "M0 2.1L2.2 0V10"),
        "2": (5, "M.1 2.6C.2 1 1.1 0 2.5 0C4 0 4.9 1 4.9 2.6C4.9 4.3 3.7 5.4 2.1 7.1C.9 8.3 .2 9 0 10H5"),
        "3": (
            4.9,
            "M.2 2C.5 .7 1.3 0 2.4 0C3.9 0 4.7 1 4.7 2.4C4.7 3.9 3.8 4.8 2.1 4.8"
                + "C3.9 4.8 4.9 5.8 4.9 7.3C4.9 9 3.9 10 2.4 10C1.2 10 .3 9.3 0 7.9"
        ),
        "4": (5.2, "M3.9 10V0L0 6.9H5.2"),
        "5": (
            4.9,
            "M4.5 0H.8L.4 4.6C.9 4.1 1.6 3.8 2.4 3.8"
                + "C4 3.8 4.9 5 4.9 6.8C4.9 8.8 3.9 10 2.3 10C1.1 10 .3 9.3 0 8"
        ),
        "6": (
            4.9,
            "M4.5 1.7C4.1 .5 3.4 0 2.6 0C.8 0 0 2 0 5.6V6.8C0 8.9 1 10 2.45 10"
                + "C4 10 4.9 8.7 4.9 6.9C4.9 5.1 4 4 2.6 4C1.2 4 .2 5 0 6.5"
        ),
        "7": (4.8, "M0 0H4.8L1.6 10"),
        "8": (
            4.9,
            "M2.45 4.7C1 4.7 .3 3.7 .3 2.4C.3 1 1.1 0 2.45 0C3.8 0 4.6 1 4.6 2.4C4.6 3.7 3.9 4.7 2.45 4.7"
                + "C.9 4.7 0 5.8 0 7.3C0 9 .9 10 2.45 10C4 10 4.9 9 4.9 7.3C4.9 5.8 4 4.7 2.45 4.7Z"
        ),
        "9": (
            4.9,
            "M.4 8.3C.8 9.5 1.5 10 2.3 10C4.1 10 4.9 8 4.9 4.4V3.2"
                + "C4.9 1.1 3.9 0 2.45 0C.9 0 0 1.3 0 3.1C0 4.9 .9 6 2.3 6C3.7 6 4.7 5 4.9 3.5"
        ),
        ",": (0.7, "M.6 9.5V10L0 11.7"),
        "/": (4.2, "M0 10L4.2 0"),
        "?": (4.5, "M0 2.6C0 .9 1 0 2.3 0C3.6 0 4.5 .9 4.5 2.4C4.5 4.3 2.3 4.6 2.3 6.8M2.3 9.9V10"),
        "°": (3, "M1.5 0C2.3 0 3 .7 3 1.5C3 2.3 2.3 3 1.5 3C.7 3 0 2.3 0 1.5C0 .7 .7 0 1.5 0Z"),
        ":": (0, "M0 3.4V3.5M0 8.4V8.5"),
        ".": (0, "M0 9.9V10"),
        "'": (0, "M0 0V2.6"),
        "-": (3, "M0 5.2H3"),
        "+": (4.4, "M0 5.2H4.4M2.2 3V7.4"),
        "(": (1.8, "M1.8 -.8C.6 .8 0 2.8 0 5C0 7.2 .6 9.2 1.8 10.8"),
        ")": (1.8, "M0 -.8C1.2 .8 1.8 2.8 1.8 5C1.8 7.2 1.2 9.2 0 10.8"),
        "&": (
            5.8,
            "M5.8 10L1.4 4.1C.8 3.3 .6 2.7 .6 2.1C.6 .8 1.4 0 2.6 0C3.8 0 4.5 .8 4.5 1.9"
                + "C4.5 3.2 3.6 3.9 2.2 4.7C.8 5.5 0 6.2 0 7.5C0 9 1 10 2.6 10C4.4 10 5.5 8.6 5.6 6.2"
        ),
        "%": (
            7,
            "M5.8 0L1.2 10M1.6 0C2.6 0 3.2 .8 3.2 2.2C3.2 3.6 2.6 4.4 1.6 4.4C.6 4.4 0 3.6 0 2.2C0 .8 .6 0 1.6 0Z"
                + "M5.4 5.6C6.4 5.6 7 6.4 7 7.8C7 9.2 6.4 10 5.4 10C4.4 10 3.8 9.2 3.8 7.8C3.8 6.4 4.4 5.6 5.4 5.6Z"
        ),
        "↑": (4.4, "M2.2 10V.5M0 3L2.2 .4L4.4 3"),
        "↓": (4.4, "M2.2 0V9.5M0 7L2.2 9.6L4.4 7"),
        "©": (
            9,
            "M4.5 .5C7 .5 9 2.5 9 5C9 7.5 7 9.5 4.5 9.5C2 9.5 0 7.5 0 5C0 2.5 2 .5 4.5 .5ZM6.3 3.5"
                + "C5.9 2.9 5.3 2.6 4.6 2.6C3.3 2.6 2.6 3.6 2.6 5C2.6 6.4 3.3 7.4 4.6 7.4C5.3 7.4 5.9 7.1 6.3 6.5"
        ),
    ]
}
