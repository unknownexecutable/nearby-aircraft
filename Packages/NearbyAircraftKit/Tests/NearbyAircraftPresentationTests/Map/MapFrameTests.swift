import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Map frame")
struct MapFrameTests {
    private let viewport = MapViewport(around: .sanFrancisco, radius: 40, size: CGSize(width: 400, height: 800))

    private func report(_ number: UInt32, at point: CGPoint, heading: Degrees = 90) -> PositionReport {
        .test(AircraftAddress(rawValue: number), at: viewport.coordinate(at: point)) { $0.heading = heading }
    }

    private func picture(of reports: [PositionReport]) -> MapPicture {
        MapPicture(for: MapRequest(viewport: viewport), of: TrackSnapshot(of: reports), at: .zero)
    }

    @Test("contains the aircraft where they are at that time, also after the map has been moved")
    func placesSymbols() throws {
        let picture = picture(of: [report(1, at: CGPoint(x: 100, y: 200))])
        let first = try #require(MapFrame(of: picture, in: viewport, at: .zero).symbols.first)
        #expect(abs(first.position.x - 100) < 0.1)
        #expect(abs(first.position.y - 200) < 0.1)
        #expect(first.heading == 90)

        let moved = viewport.panned(by: CGSize(width: 30, height: 0)).zoomed(by: 2, at: .zero)
        let later = try #require(MapFrame(of: picture, in: moved, at: Timestamp(seconds: 36)).symbols.first)
        let flownDistance = 4 / viewport.milesPerPoint
        #expect(abs(later.position.x - 2 * (130 + flownDistance)) < 1, "4 miles in 36 seconds at 400 knots")
        #expect(abs(later.position.y - 400) < 1)
    }

    @Test("leaves out aircraft that are not on the screen")
    func leavesOutInvisibleAircraft() {
        let points = [CGPoint(x: 10, y: 10), CGPoint(x: -10, y: 10), CGPoint(x: -40, y: 10), CGPoint(x: 10, y: 830)]
        let picture = picture(of: points.enumerated().map { report(UInt32($0) + 1, at: $1) })
        #expect(Set(MapFrame(of: picture, in: viewport, at: .zero).symbols.map(\.id.rawValue)) == [1, 2])
    }

    @Test("finds the aircraft closest to a tap")
    func findsTappedAircraft() {
        let frame = MapFrame(
            of: picture(of: [report(1, at: CGPoint(x: 100, y: 200)), report(2, at: CGPoint(x: 130, y: 200))]),
            in: viewport,
            at: .zero
        )
        #expect(frame.symbol(at: CGPoint(x: 110, y: 205))?.id.rawValue == 1)
        #expect(frame.symbol(at: CGPoint(x: 120, y: 205))?.id.rawValue == 2)
        #expect(frame.symbol(at: CGPoint(x: 100, y: 240)) == nil)
    }

    @Test("needs fewer frames on a map of a larger area")
    func limitsFrameRate() {
        func interval(radius: NauticalMiles) -> Seconds {
            MapViewport(around: .sanFrancisco, radius: radius, size: CGSize(width: 400, height: 800)).frameInterval
        }
        // At 600 knots, an aircraft flies 0.05 miles in 0.3 seconds, which are a quarter of a pixel on this map.
        #expect(abs(interval(radius: 120) - 0.3) < 0.001)
        #expect(interval(radius: 1) == 1.0 / 60)
        #expect(interval(radius: 2000) == 0.5)
    }

    @Test("shows a recording at any date")
    func showsRecording() throws {
        let start = Date(timeIntervalSince1970: 1_798_315_200)
        var builder = TrafficRecording.Builder(
            bounds: viewport.boundingBox(expandedBy: 0.5),
            projection: viewport.projection
        )
        for (elapsed, x) in [(0.0, 100.0), (60.0, 200.0)] {
            builder.add(RecordedPosition(Track(report(1, at: CGPoint(x: x, y: 200))), date: start + elapsed))
        }
        let recording = builder.recording(of: start...(start + 60))
        func symbol(at elapsed: Seconds, _ selection: TrafficSelection = TrafficSelection()) -> MapFrame.Symbol? {
            MapFrame(of: recording, in: viewport, at: start + elapsed, selection).symbols.first
        }
        let position = try #require(symbol(at: 30)).position
        #expect(abs(position.x - 150) < 0.5)
        #expect(abs(position.y - 200) < 0.5)
        #expect(symbol(at: -1) == nil)

        var selection = TrafficSelection()
        selection.filter.groups = [.helicopters]
        #expect(symbol(at: 30, selection) == nil)
    }

    @Test("shows the aircraft of a scene at the same places as those of the map")
    func showsScene() throws {
        let report = report(1, at: CGPoint(x: 250, y: 300), heading: 200)
        let area = CoverageArea(center: .sanFrancisco, radius: 40)
        let scene = SkyScene(of: TrackSnapshot(of: [report]), in: area, at: .zero)
        let time = Timestamp(seconds: 20)
        let fromScene = try #require(MapFrame(of: scene, in: viewport, at: time).symbols.first)
        let fromMap = try #require(MapFrame(of: picture(of: [report]), in: viewport, at: time).symbols.first)
        #expect(hypot(fromScene.position.x - fromMap.position.x, fromScene.position.y - fromMap.position.y) < 0.5)
    }
}
