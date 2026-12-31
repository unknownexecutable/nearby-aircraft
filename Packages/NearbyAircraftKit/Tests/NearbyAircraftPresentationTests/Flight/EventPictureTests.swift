import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Picture of an event")
struct EventPictureTests {
    private static let projection = LocalProjection(center: .sanFrancisco)

    /// Circles around the user.
    private static func circles(radius: NauticalMiles, altitudes: ClosedRange<Feet> = 1000...1000) -> EventPicture.Path
    {
        let points = (0...60).map { index in
            let angle = Double(index) / 20 * 2 * .pi
            let share = Double(index) / 60
            return (
                position: projection.coordinate(of: LocalPoint(x: radius * sin(angle), y: radius * cos(angle))),
                altitude: Altitude.feet(altitudes.lowerBound + share * (altitudes.upperBound - altitudes.lowerBound))
            )
        }
        return EventPicture.Path(type: "AS50", heading: 90, points: points)
    }

    private static func points(of drawing: LineDrawing) -> [CGPoint] {
        drawing.shapes.filter { $0.color != .background }.flatMap(\.elements).flatMap(\.points)
    }

    @Test("fits into its frame, also with several aircraft")
    func fits() throws {
        let picture = try #require(EventPicture(of: [Self.circles(radius: 2), Self.circles(radius: 5)]))
        let frame = CGRect(origin: .zero, size: EventPicture.size)
        #expect(Self.points(of: picture.drawing).allSatisfy { frame.contains($0) })
    }

    @Test("has the colors of the heights, and the oldest part is the faintest")
    func colors() throws {
        let picture = try #require(EventPicture(of: [Self.circles(radius: 2, altitudes: 2000...30_000)]))
        let lines = picture.drawing.shapes.filter { $0.elements.count > 2 && $0.style == .line(width: 1.5) }
        let (first, last) = try (#require(lines.first), #require(lines.last))
        #expect(first.color != last.color)
        #expect(first.opacity < last.opacity)
        #expect(last.opacity == 1)
    }

    @Test("does not make a helicopter that stays in one place look like one that flies around")
    func staysSmall() throws {
        let picture = try #require(EventPicture(of: [Self.circles(radius: 0.02)]))
        let line = picture.drawing.shapes.filter { $0.style == .line(width: 1.5) }.flatMap(\.elements).flatMap(\.points)
        let xs = line.map(\.x)
        #expect(try #require(xs.max()) - #require(xs.min()) < 4)
    }

    @Test("does not exist without a path")
    func isMissing() {
        #expect(EventPicture(of: []) == nil)
        #expect(EventPicture(of: [EventPicture.Path(type: "AS50", heading: nil, points: [])]) == nil)
    }

    @Test("shows what the aircraft have flown since the event began", .onSimulatedPhone)
    func model() throws {
        let circling = SimulatedAircraft(
            address: .test,
            callsign: "N510PD",
            type: "AS50",
            start: .sanFrancisco,
            heading: 0,
            groundSpeed: 70,
            altitude: 900,
            turnRate: 4
        )
        let phone = try SimulatedPhone(sky: SimulatedSky(aircraft: [circling]))
        try phone.run {
            phone.openApp()
            try await phone.wait(420)
            let event = try #require(phone.app.nearbyEvents?.current.first)
            #expect(event.kind == .circling)
            let picture = try #require(await phone.app.picture(of: event))
            #expect(picture.drawing.shapes.count > 4)
        }
    }
}
