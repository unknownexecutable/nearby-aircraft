import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Drawing of the upper air")
struct UpperAirDrawingTests {
    private func barb(_ speed: Knots, from direction: Degrees = 270, isNorthern: Bool = true) -> WindBarb {
        let wind = UpperAir.Wind(direction: direction, speed: speed, isMeasured: true)
        return WindBarb(wind, at: .zero, length: 30, isNorthern: isNorthern)
    }

    @Test(
        "shows the speed with triangles for 50 knots and lines for 10 and 5",
        arguments: [(2.0, 0, 0), (5, 0, 1), (18, 0, 2), (47, 0, 5), (50, 1, 0), (93, 1, 5), (98, 2, 0), (113, 2, 2)]
    )
    func showsSpeed(speed: Knots, triangleCount: Int, lineCount: Int) {
        let barb = barb(speed)
        #expect(barb.triangles.count == 4 * triangleCount)
        // One more for the staff.
        #expect(barb.lines.count == 2 * (lineCount + 1))
    }

    @Test("points to where the wind comes from, with the lines on the side of the low pressure")
    func showsDirection() throws {
        let west = barb(20)
        let staff = try #require(west.lines[1].end)
        #expect(abs(staff.x + 30) < 0.001)
        #expect(abs(staff.y) < 0.001)
        // With a wind from the west, the low pressure is in the north.
        #expect(try #require(west.lines[3].end).y < -5)
        #expect(try #require(barb(20, isNorthern: false).lines[3].end).y > 5)
        let south = try #require(barb(20, from: 180).lines[1].end)
        #expect(south.y > 29)
    }

    @Test("names the altitudes at which contrails form, and marks the closest aircraft")
    func showsContrails() throws {
        let phone = try SimulatedPhone(sky: SimulatedSky(count: 300, around: .sanFrancisco, radius: 200, seed: 8))
        try phone.run {
            phone.openApp()
            try await phone.wait(600)
            let app = phone.app
            var names: [String] = []
            let drawing = try #require(
                app.upperAirDrawing(at: app.clock.now) { air in
                    UpperAirDrawing.Texts(
                        title: "Upper air",
                        source: "\(air.aircraftCount)",
                        contrails: "Contrails",
                        possibleContrails: "Possible",
                        altitude: { "\($0)" },
                        temperature: { temperature in
                            names.append("\(temperature)")
                            return "\(temperature)"
                        },
                        wind: { "\($0.speed)" }
                    )
                }
            )
            #expect(names.count == 9)
            let bounds = CGRect(origin: .zero, size: UpperAirDrawing.size).insetBy(dx: -1, dy: -1)
            let points = drawing.drawing.shapes.flatMap(\.elements).compactMap(\.end)
            #expect(points.allSatisfy(bounds.contains))
            let isHighlighted = drawing.drawing.shapes.contains { $0.color == .highlight && !$0.elements.isEmpty }
            let closest = try #require(app.closestAircraft)
            let altitude = try #require(app.scene.value?[closest]?.track.altitude.feet)
            #expect(isHighlighted == (23_000...42_000).contains(altitude))
        }
    }
}
