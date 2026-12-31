import Foundation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Drawing of a pass of the Space Station")
struct SpaceStationDrawingTests {
    private static let start = Date(timeIntervalSince1970: 1_800_000_000)
    private static let middle = CGPoint(
        x: SpaceStationDrawing.size.width / 2,
        y: SpaceStationDrawing.size.height / 2
    )
    private let pass: SpaceStationPass

    /// From the west over the zenith to the east, in six minutes.
    init() throws {
        let points = (0...18).map { index in
            let height = Degrees(10 * index)
            return SpaceStationPass.Point(
                date: Self.start + 20 * Double(index),
                azimuth: height <= 90 ? 270 : 90,
                elevation: height <= 90 ? height : 180 - height
            )
        }
        pass = try #require(SpaceStationPass(points))
    }

    /// The middle of the modules, which nothing else in the drawing has the color and the style of.
    private func station(at seconds: Seconds) throws -> CGPoint {
        let drawing = SpaceStationDrawing(of: pass, at: Self.start + seconds).drawing
        let modules = try #require(drawing.shapes.last { $0.color == .ink && $0.style == .silhouette })
        let points = modules.elements.compactMap(\.end)
        let (x, y) = (points.map(\.x), points.map(\.y))
        return CGPoint(
            x: (try #require(x.min()) + #require(x.max())) / 2,
            y: (try #require(y.min()) + #require(y.max())) / 2
        )
    }

    @Test("shows the station where it is, and before and after the pass at the ends of its way")
    func movesStation() throws {
        for (seconds, x) in [(-500.0, -140.0), (0, -140), (90, -70), (180, 0), (250, 140 * 70 / 180), (900, 140)] {
            let place = try station(at: seconds)
            #expect(abs(place.x - Self.middle.x - x) < 1, "\(seconds)")
            #expect(abs(place.y - Self.middle.y) < 1, "\(seconds)")
        }
    }

    @Test("knows at which time the station is closest to the finger")
    func findsDate() {
        for (x, seconds) in [(-300.0, 0.0), (-70, 90), (0, 180), (70, 270), (300, 360)] {
            let point = CGPoint(x: Self.middle.x + x, y: Self.middle.y + 40)
            let date = SpaceStationDrawing.date(on: pass, closestTo: point)
            #expect(abs(date.timeIntervalSince(Self.start) - seconds) < 1, "\(x)")
        }
    }

    @Test("has a dot for each minute")
    func showsMinutes() {
        let dots = SpaceStationDrawing(of: pass, at: Self.start).drawing.shapes.filter { shape in
            shape.color == .flash && shape.style == .silhouette && shape.opacity == 1
        }
        #expect(dots.count == 6)
    }
}
