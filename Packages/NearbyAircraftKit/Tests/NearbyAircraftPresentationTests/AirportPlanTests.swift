import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Plan of an airport")
struct AirportPlanTests {
    private let airport: Atlas.Airport
    private let plan: AirportPlan
    private let device: TestDevice
    private let core: AircraftCore

    init() throws {
        airport = try #require(Atlas.bundled.airport("DEN"))
        plan = AirportPlan(of: airport)
        device = try TestDevice()
        core = device.makeCore()
    }

    /// Returns the board while an aircraft is about to land.
    private func board(approaching runway: String) throws -> AirportBoard {
        device.network.sky = SimulatedSky(aircraft: [try .approaching(runway, callsign: "UAL1")])
        let boards = Locked<[AirportBoard]>([])
        let stream = core.airportBoard(of: airport)
        let task = core.environment.startTask {
            for await board in stream { boards.withLock { $0.append(board) } }
        }
        try device.advance(by: 15)
        task.cancel()
        return try #require(boards.value.last)
    }

    private func runways(in drawing: LineDrawing) -> [LineDrawing.Shape] {
        drawing.shapes.filter { $0.style == .line(width: 7, isRounded: false) }
    }

    @Test("shows each runway once, and everything is in the picture")
    func showsRunways() {
        let drawing = plan.drawing(of: AirportBoard(), at: .zero)
        #expect(runways(in: drawing).count == Atlas.bundled.runways(of: airport).count)
        let frame = CGRect(origin: .zero, size: AirportPlan.size)
        #expect(drawing.shapes.flatMap(\.elements).compactMap(\.end).allSatisfy(frame.contains))
    }

    @Test("shows the runway in use in another color, and the aircraft that comes closer to it")
    func showsArrival() throws {
        let board = try board(approaching: "DEN 16R")
        let arrival = try #require(board.arrivals.first)
        /// Returns how far north of the runway the aircraft is.
        func height(before landing: Seconds) throws -> Double {
            let drawing = plan.drawing(of: board, at: arrival.time - landing)
            let runway = try #require(runways(in: drawing).first { $0.color == .evening(0) })
            #expect(runways(in: drawing).count { $0.color == .evening(0) } == 1)
            let color = LineDrawing.Color.height(arrival.track.altitude)
            let symbol = try #require(drawing.shapes.last { $0.color == color && $0.style == .silhouette })
            let start = try #require(runway.elements.compactMap(\.end).map(\.y).min())
            return start - (try #require(symbol.elements.compactMap(\.end).map(\.y).max()))
        }
        // The aircraft comes from the north and lands to the south.
        #expect(try height(before: 200) > height(before: 60) + 20)
        #expect(try height(before: 60) > 0)
    }

    @Test("lets the arrow fly with the wind")
    func showsWind() throws {
        let board = try board(approaching: "DEN 16R")
        #expect(board.weather?.windDirection == 290)
        let shapes = plan.drawing(of: board, at: .zero).shapes
        let shaft = try #require(shapes.first { $0.color == .flash && $0.style == .line(width: 2) })
        let points = shaft.elements.compactMap(\.end)
        #expect(points[1].x > points[0].x)
        #expect(points[1].y > points[0].y)
    }

    @Test("is empty for an airport without known runways")
    func isEmpty() throws {
        #expect(!plan.isEmpty)
        let area = BoundingBox(around: airport.coordinate, radius: 300)
        let airports = Atlas.bundled.airports(in: area, atLeast: .heliport, limit: 3000)
        let other = try #require(airports.first { Atlas.bundled.runways(of: $0).isEmpty })
        #expect(AirportPlan(of: other).isEmpty)
    }
}
