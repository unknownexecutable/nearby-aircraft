import Foundation
import NearbyAircraftCore

/// The temperature and the wind at each altitude, and where contrails form.
public struct UpperAirDrawing: Sendable {
    /// The words in the drawing, in the language and the units of the user. The letters are Latin.
    public struct Texts {
        let title: String
        let source: String
        let contrails: String
        let possibleContrails: String
        let altitude: (Feet) -> String
        /// - Parameter temperature: In degrees Celsius.
        let temperature: (_ temperature: Double) -> String
        let wind: (UpperAir.Wind) -> String

        public init(
            title: String,
            source: String,
            contrails: String,
            possibleContrails: String,
            altitude: @escaping (Feet) -> String,
            temperature: @escaping (_ temperature: Double) -> String,
            wind: @escaping (UpperAir.Wind) -> String
        ) {
            func supported(_ text: String) -> String { StrokeFont.supported(text) ?? "" }
            self.title = supported(title)
            self.source = supported(source)
            self.contrails = supported(contrails)
            self.possibleContrails = supported(possibleContrails)
            self.altitude = { supported(altitude($0)) }
            self.temperature = { supported(temperature($0)) }
            self.wind = { supported(wind($0)) }
        }
    }

    public static let size = CGSize(width: 360, height: 452)
    public let drawing: LineDrawing

    private static let step: Feet = 2000
    private static let rowHeight = 42.0
    /// Where the highest altitude is.
    private static let top = 76.0
    private static let (left, right) = (18.0, 342.0)
    /// To the right of the altitudes.
    private static let field = 104.0...342.0

    private static let titleFont = StrokeFont(height: 12, widthScale: 0.95, lineWidth: 1.5)
    private static let textFont = StrokeFont(height: 8.4, lineWidth: 1.1)
    private static let valueFont = StrokeFont(height: 11, lineWidth: 1.3)

    /// - Parameters:
    ///   - traffic: The altitudes of the aircraft around the user.
    ///   - highlighted: That of the closest one.
    init(
        of air: UpperAir,
        traffic: [Feet],
        highlighted: Feet?,
        isNorthern: Bool,
        _ texts: Texts
    ) {
        var drawing = LineDrawing()
        drawing.add(.rectangle(CGRect(origin: .zero, size: Self.size)), .area, .background)
        drawing.write(texts.title, at: CGPoint(x: Self.left, y: 18), in: Self.titleFont, .ink)
        drawing.write(
            texts.source,
            at: CGPoint(x: Self.right, y: 21),
            in: Self.textFont,
            .dimmedInk,
            alignment: .trailing
        )
        Self.addScale(to: &drawing)
        Self.addContrails(in: air, texts, to: &drawing)
        for altitude in stride(
            from: UpperAir.altitudes.lowerBound,
            through: UpperAir.altitudes.upperBound,
            by: Self.step
        ) {
            let y = Self.y(of: altitude)
            drawing.add(
                .line(from: CGPoint(x: Self.field.lowerBound, y: y), to: CGPoint(x: Self.field.upperBound, y: y)),
                .line(width: 0.6),
                .phosphor,
                opacity: 0.22
            )
            func write(
                _ text: String,
                _ font: StrokeFont,
                _ color: LineDrawing.Color,
                x: Double,
                isTrailing: Bool = false
            ) {
                drawing.write(
                    text,
                    at: CGPoint(x: x, y: y - font.height / 2),
                    in: font,
                    color,
                    alignment: isTrailing ? .trailing : .leading,
                    haloWidth: 5
                )
            }
            write(texts.altitude(altitude), Self.textFont, .height(.feet(altitude)), x: Self.left)
            write(texts.temperature(air.temperature(at: altitude)), Self.valueFont, .ink, x: 158, isTrailing: true)
            guard let wind = air.wind(at: altitude) else { continue }
            // What is only calculated is less certain.
            let color: LineDrawing.Color = wind.isMeasured ? .ink : .dimmedInk
            let barb = WindBarb(wind, at: CGPoint(x: 238, y: y), length: 30, isNorthern: isNorthern)
            drawing.add(barb.lines, .line(width: 1.2), color)
            drawing.add(barb.triangles, .silhouette, color)
            write(texts.wind(wind), Self.valueFont, color, x: Self.right, isTrailing: true)
        }
        for altitude in traffic { Self.add([altitude], .height(.feet(altitude)), opacity: 0.8, to: &drawing) }
        Self.add([highlighted].compactMap(\.self), .highlight, opacity: 1, to: &drawing)
        self.drawing = drawing
    }

    private static func y(of altitude: Feet) -> Double {
        top + (UpperAir.altitudes.upperBound - altitude) / step * rowHeight
    }

    /// The colors of the heights, beside the altitudes.
    private static func addScale(to drawing: inout LineDrawing) {
        let count = 40
        let (top, bottom) = (y(of: UpperAir.altitudes.upperBound + 2000), y(of: UpperAir.altitudes.lowerBound - 1000))
        let height = (bottom - top) / Double(count)
        for index in 0..<count {
            let y = top + (Double(index) + 0.5) * height
            let altitude = UpperAir.altitudes.upperBound - (y - Self.top) / rowHeight * step
            drawing.add(
                .line(from: CGPoint(x: 84, y: y), to: CGPoint(x: 96, y: y)),
                .line(width: height, isRounded: false),
                .height(.feet(altitude)),
                opacity: 0.22
            )
        }
    }

    /// Every aircraft is a short line on the scale.
    private static func add(
        _ altitudes: [Feet],
        _ color: LineDrawing.Color,
        opacity: Double,
        to drawing: inout LineDrawing
    ) {
        let range = (UpperAir.altitudes.lowerBound - 1000)...(UpperAir.altitudes.upperBound + 2000)
        let lines = altitudes.filter(range.contains).flatMap { altitude in
            let y = y(of: altitude)
            return [LineDrawing.Element].line(from: CGPoint(x: 84, y: y), to: CGPoint(x: 96, y: y))
        }
        drawing.add(lines, .line(width: 1.6, isRounded: false), color, opacity: opacity)
    }

    /// Hatches the altitudes at which contrails form.
    private static func addContrails(in air: UpperAir, _ texts: Texts, to drawing: inout LineDrawing) {
        let altitudes = stride(from: UpperAir.altitudes.lowerBound, through: UpperAir.altitudes.upperBound, by: 100)
        for (contrail, name, opacity) in [
            (Contrail.certain, texts.contrails, 0.5), (.possible, texts.possibleContrails, 0.2),
        ] {
            let layer = altitudes.filter { air.contrail(at: $0) == contrail }
            guard let bottom = layer.first, let top = layer.last, top - bottom >= 1000 else { continue }
            // At the ends, the layer goes on beyond the drawing.
            let minimumY = y(of: top == UpperAir.altitudes.upperBound ? top + step / 2 : top)
            let maximumY = y(of: bottom == UpperAir.altitudes.lowerBound ? bottom - step / 2 : bottom)
            let (left, right) = (field.lowerBound, field.upperBound)
            let frame = CGRect(x: left, y: minimumY, width: right - left, height: maximumY - minimumY)
            drawing.add(hatching(of: frame), .line(width: 0.7), .flash, opacity: opacity)
            // Between two of the lines, there is room for the name.
            let nameY = y(of: (bottom / step).rounded(.up) * step + step / 2) - textFont.height / 2
            guard nameY > minimumY else { continue }
            drawing.write(name, at: CGPoint(x: left + 6, y: nameY), in: textFont, .dimmedInk, haloWidth: 5)
        }
    }

    /// Diagonal lines that end at the edges.
    private static func hatching(of frame: CGRect) -> [LineDrawing.Element] {
        stride(from: frame.minX - frame.height, through: frame.maxX, by: 7).flatMap { x -> [LineDrawing.Element] in
            // The line goes up to the right, from the bottom edge at x.
            let start = max(x, frame.minX)
            let end = min(x + frame.height, frame.maxX)
            guard end > start else { return [] }
            return .line(
                from: CGPoint(x: start, y: frame.maxY - (start - x)),
                to: CGPoint(x: end, y: frame.maxY - (end - x))
            )
        }
    }
}
