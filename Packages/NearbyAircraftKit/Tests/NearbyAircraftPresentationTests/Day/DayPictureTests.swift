import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Picture of the day")
struct DayPictureTests {
    private static let start = Date(timeIntervalSince1970: 1_798_315_200)
    private static let area = CoverageArea(center: .sanFrancisco, radius: 25)

    /// Returns the path of an aircraft that flies straight ahead.
    ///
    /// - Parameter y: How far north of the user it crosses the picture, in miles.
    private static func path(
        y: Double,
        length: Double = 20,
        speed: Knots = 250,
        type: ShortCode = "B738",
        at time: Seconds = 0,
        altitude: Feet = 30_000,
        climb: Feet = 0
    ) -> RecordedPath {
        let projection = LocalProjection(center: .sanFrancisco)
        var builder = RecordedPath.Builder(center: .sanFrancisco)
        let duration = length / speed * 3600
        let count = Int((duration / 60).rounded(.up))
        for index in 0...count {
            let elapsed = duration * Double(index) / Double(count)
            let point = LocalPoint(x: -length / 2 + speed * elapsed / 3600, y: y)
            let report = PositionReport.test(at: projection.coordinate(of: point)) {
                $0.type = type
                $0.altitude = .feet(altitude + climb * Double(index) / Double(count))
            }
            builder.add(RecordedPosition(Track(report), date: start + time + elapsed))
        }
        return builder.paths()[0]
    }

    private static func picture(
        _ paths: [RecordedPath],
        _ types: [ShortCode] = [],
        on map: BaseMap? = nil
    ) async -> DayPicture {
        await DayPicture(
            of: DailyTraffic(paths, in: area),
            types.compactMap(Atlas.bundled.aircraftType),
            on: map,
            DayPicture.Texts(
                date: "Dec 26, 2026",
                counts: [("214", "Aircraft"), ("73", "Types")],
                facts: [("Rarest", "Hawker 1000")]
            )
        )
    }

    /// The paths without the special ones.
    private static func exposures(of picture: DayPicture) -> [LineDrawing.Shape] {
        picture.layers.dropFirst().dropLast(2).flatMap(\.shapes)
    }

    @Test("becomes darker with more traffic, so that it is never white")
    func adjustsBrightness() async throws {
        var opacities: [Double] = []
        for count in [1, 100, 1000, 10_000] {
            let paths = (0..<count).map { Self.path(y: 40 * Double($0) / Double(count) - 20) }
            let exposures = Self.exposures(of: await Self.picture(paths))
            #expect(exposures.count == count)
            opacities.append(try #require(exposures.first).opacity)
        }
        #expect(opacities == opacities.sorted(by: >))
        #expect(opacities[0] == 0.55)
        #expect(opacities[3] == 0.04)
    }

    @Test("shows the shores around the user below the traffic")
    func showsShores() async throws {
        func corner(_ latitude: Degrees, _ longitude: Degrees) -> Coordinate {
            Coordinate(clampingLatitude: latitude, longitude: longitude)
        }
        var map = BaseMap(center: .sanFrancisco, radius: 25)
        map.land = [[corner(37.6, -122.6), corner(37.9, -122.5), corner(37.7, -122.3), corner(37.6, -122.6)]]
        let withoutMap = await Self.picture([Self.path(y: 5)])
        let withMap = await Self.picture([Self.path(y: 5)], on: map)
        #expect(try #require(withoutMap.layers.first).shapes.count == 1)
        let shapes = try #require(withMap.layers.first).shapes
        #expect(shapes.contains { $0.color == .water })
        #expect(shapes.last?.color == .flash)
        #expect(shapes.last?.elements.count ?? 0 > 3)
    }

    @Test("shows the heights of the aircraft in the colors of the evening sky")
    func showsHeights() async {
        let low = Self.exposures(of: await Self.picture([Self.path(y: 5, altitude: 0)]))
        let high = Self.exposures(of: await Self.picture([Self.path(y: 5, altitude: 40_000)]))
        #expect(low.map(\.color) == [.evening(0)])
        #expect(high.map(\.color) == [.evening(1)])
        let climbing = Self.exposures(of: await Self.picture([Self.path(y: 5, altitude: 0, climb: 40_000)]))
        #expect(climbing.count > 3)
        #expect(climbing.first?.color == .evening(0))
        // The parts of the path follow each other without a gap.
        for (part, next) in zip(climbing, climbing.dropFirst()) {
            #expect(part.elements.last?.end == next.elements.first?.end)
        }
    }

    @Test("shows slow aircraft brighter than fast ones")
    func showsSlowAircraft() async {
        let paths = (0..<1000).map { Self.path(y: 0.02 * Double($0) - 10, speed: $0.isMultiple(of: 2) ? 100 : 500) }
        let exposures = Self.exposures(of: await Self.picture(paths))
        let (slow, fast) = (exposures[0].opacity, exposures[1].opacity)
        #expect(abs(slow / fast - 4) < 0.01)
    }

    @Test("adds the traffic in the order of the day")
    func addsTrafficInOrder() async {
        // The last ones are the farthest in the north.
        let paths = (0..<48).map { Self.path(y: -20 + 0.8 * Double($0), at: 600 * Double($0)) }
        let layers = await Self.picture(paths).layers.dropFirst().dropLast(2)
        #expect(layers.count == 24)
        #expect(layers.allSatisfy { $0.shapes.count == 2 })
        let heights = layers.compactMap { $0.shapes.first?.elements.first?.end?.y }
        #expect(heights == heights.sorted(by: >))
    }

    @Test("emphasizes and names the rarest types")
    func namesRareTypes() async throws {
        let paths = [Self.path(y: 5, type: "B738"), Self.path(y: -5, type: "B36T"), Self.path(y: 9, type: "H25C")]
        let picture = await Self.picture(paths, ["H25C", "B36T", "B738"])
        let names = picture.layers[picture.layers.count - 2]
        let emphasized = names.shapes.filter { $0.style == .line(width: 1.4) }
        // A Boeing 737 is not special.
        #expect(emphasized.count == 2)
        let plain = await Self.picture(paths, ["B738"])
        #expect(plain.layers[plain.layers.count - 2].shapes.count < names.shapes.count)
    }

    @Test("has a caption even if nothing was recorded")
    func survivesEmptyDay() async throws {
        let picture = await Self.picture([])
        #expect(Self.exposures(of: picture).isEmpty)
        let caption = try #require(picture.layers.last)
        #expect(caption.shapes.count > 5)
        let bounds = CGRect(origin: .zero, size: DayPicture.size).insetBy(dx: -1, dy: -1)
        #expect(caption.shapes.flatMap(\.elements).compactMap(\.end).allSatisfy(bounds.contains))
    }
}
