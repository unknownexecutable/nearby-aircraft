import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Map picture")
struct MapPictureTests {
    private static let losAngeles = Coordinate(clampingLatitude: 34.05, longitude: -118.24)
    private static let size = CGSize(width: 400, height: 800)
    private let start = Date(timeIntervalSince1970: 1_798_315_200)
    private let viewport = MapViewport(around: losAngeles, radius: 200, size: size)

    /// Returns all aircraft of a sky, `elapsed` seconds after the start.
    private func snapshot(_ sky: SimulatedSky, after elapsed: Seconds = 0) -> TrackSnapshot {
        let time = Timestamp(seconds: elapsed)
        return TrackSnapshot(of: sky.positions(at: start + elapsed).map { $0.report(timestamp: time) })
    }

    /// The aircraft that fly over the visible part of the map.
    private func visibleTracks(in snapshot: TrackSnapshot) -> [Track] {
        snapshot.tracks(in: viewport.boundingBox, at: .zero).filter { !$0.altitude.isGround }
    }

    private func screenPositions(
        in picture: MapPicture,
        _ viewport: MapViewport,
        at time: Timestamp
    ) -> [AircraftAddress: CGPoint] {
        let placement = viewport.placement(of: picture.projection)
        return picture.aircraft.reduce(into: [:]) { positions, aircraft in
            positions[aircraft.id] = aircraft.trajectory.point(at: time).map { placement.point($0.position) }
        }
    }

    @Test("contains the aircraft on the screen and in a margin around it")
    func containsVisibleAircraft() {
        // So few that there is room for all.
        let snapshot = snapshot(SimulatedSky(count: 300, around: Self.losAngeles, radius: 900, seed: 5))
        let picture = MapPicture(for: MapRequest(viewport: viewport), of: snapshot, at: .zero)
        let visible = visibleTracks(in: snapshot).map(\.address)
        #expect(visible.count > 10)
        #expect(picture.totalCount == visible.count)
        #expect(picture.hiddenCount <= 1)
        #expect(picture.aircraft.count > visible.count)
    }

    @Test("tells when the last aircraft was received if that is minutes ago")
    func reportsOutdatedReception() {
        let snapshot = snapshot(SimulatedSky(count: 300, around: Self.losAngeles, radius: 900, seed: 5))
        let picture = MapPicture(for: MapRequest(viewport: viewport), of: snapshot, at: .zero)
        #expect(picture.outdatedReception(at: Timestamp(seconds: 60)) == nil)
        #expect(picture.outdatedReception(at: Timestamp(seconds: 120)) == .zero)
    }

    @Test("shows every aircraft where it is")
    func placesAircraft() throws {
        let snapshot = snapshot(SimulatedSky(count: 4000, around: Self.losAngeles, radius: 900, seed: 5))
        let picture = MapPicture(for: MapRequest(viewport: viewport), of: snapshot, at: .zero)
        #expect(picture.aircraft.count > 200)
        for (address, position) in screenPositions(in: picture, viewport, at: .zero) {
            let expected = viewport.point(of: try #require(snapshot[address]).position)
            #expect(hypot(position.x - expected.x, position.y - expected.y) < 0.01)
        }
    }

    @Test("tells how many aircraft are missing for lack of room")
    func countsHiddenAircraft() {
        let snapshot = snapshot(SimulatedSky(count: 9000, around: Self.losAngeles, radius: 300, seed: 5))
        let picture = MapPicture(for: MapRequest(viewport: viewport), of: snapshot, at: .zero)
        #expect(picture.totalCount == visibleTracks(in: snapshot).count)
        #expect(picture.hiddenCount > 1000)
        #expect(picture.aircraft.count <= Decluttering.maximumCount)
    }

    @Test("contains only aircraft that match the filter, and those that are pinned")
    func appliesFilter() throws {
        let snapshot = snapshot(SimulatedSky(count: 4000, around: Self.losAngeles, radius: 900, seed: 5))
        let pinned = try #require(visibleTracks(in: snapshot).first { $0.airframe != .helicopter })
        var request = MapRequest(viewport: viewport)
        request.traffic.pinnedAircraft = [pinned.address]
        request.traffic.filter.groups = [.helicopters]
        let tracks = MapPicture(for: request, of: snapshot, at: .zero).aircraft.map(\.track)
        #expect(tracks.count > 5)
        #expect(tracks.contains { $0.address == pinned.address })
        #expect(tracks.allSatisfy { AircraftGroup(of: $0) == .helicopters || $0.address == pinned.address })
    }

    @Test(
        "predicts landings, except on a map of an area so large that nobody could see them",
        arguments: ["DEN 16R", "LPB 28"]
    )
    func predictsLandings(runwayName: String) throws {
        let aircraft = try SimulatedAircraft.approaching(runwayName, callsign: "UAL1")
        // Two miles before the runway.
        let snapshot = snapshot(SimulatedSky(aircraft: [aircraft]), after: 160)
        func runway(radius: NauticalMiles) -> String? {
            let viewport = MapViewport(around: aircraft.start, radius: radius, size: Self.size)
            let picture = MapPicture(for: MapRequest(viewport: viewport), of: snapshot, at: Timestamp(seconds: 160))
            return picture.aircraft.first?.trajectory.landing?.runway.name
        }
        #expect(runway(radius: 40) == runwayName)
        #expect(runway(radius: 400) == nil)
    }

    @Test("does not show an aircraft behind the runway if nobody has received its landing")
    func leavesOutLandedAircraft() throws {
        let aircraft = try SimulatedAircraft.approaching("SFO 28R", callsign: "UAL1")
        let snapshot = snapshot(SimulatedSky(aircraft: [aircraft]), after: 204)
        let request = MapRequest(viewport: MapViewport(around: aircraft.start, radius: 40, size: Self.size))
        func picture(after elapsed: Seconds) -> MapPicture {
            MapPicture(for: request, of: snapshot, at: Timestamp(seconds: 204 + elapsed))
        }
        #expect(picture(after: 5).aircraft.count == 1)
        #expect(picture(after: 5).totalCount == 1)
        #expect(picture(after: 60).aircraft.isEmpty)
        #expect(picture(after: 60).totalCount == 0)
    }

    @Test("continues from the previous picture without a jump, even if the map was moved and zoomed")
    func continuesPreviousPicture() throws {
        let sky = SimulatedSky(count: 900, around: Self.losAngeles, radius: 250, seed: 6)
        var random = SeededGenerator(seed: 63)
        var viewport = MapViewport(around: Self.losAngeles, radius: 150, size: Self.size)
        var elapsed = 0.0
        var previous = MapPicture(for: MapRequest(viewport: viewport), of: snapshot(sky), at: .zero)
        var comparisonCount = 0
        for _ in 0..<30 {
            elapsed += .random(in: 1...12, using: &random)
            let time = Timestamp(seconds: elapsed)
            let translation = CGSize(
                width: .random(in: -60...60, using: &random),
                height: .random(in: -60...60, using: &random)
            )
            viewport = viewport.panned(by: translation)
                .zoomed(by: .random(in: 0.7...1.4, using: &random), at: CGPoint(x: 200, y: 400))
            let next = MapPicture(
                for: MapRequest(viewport: viewport),
                of: snapshot(sky, after: elapsed),
                at: time,
                previous: previous
            )
            let before = screenPositions(in: previous, viewport, at: time)
            for (address, position) in screenPositions(in: next, viewport, at: time) {
                // An aircraft that hardly moves is drawn at its new position at once.
                guard let old = before[address],
                    next.aircraft.first(where: { $0.id == address })?.track.groundSpeed ?? 0 > 20
                else { continue }
                #expect(hypot(position.x - old.x, position.y - old.y) < 0.1, "\(address) after \(elapsed) seconds")
                comparisonCount += 1
            }
            previous = next
        }
        #expect(comparisonCount > 3000)
    }

    @Test("can be used until the map has moved far, there are new tracks, or the user wants to see something else")
    func staysCurrent() {
        let viewport = MapViewport(around: Self.losAngeles, radius: 80, size: Self.size)
        let request = MapRequest(viewport: viewport)
        let snapshot = TrackSnapshot(of: [.test()])
        let picture = MapPicture(for: request, of: snapshot, at: .zero)
        func isCurrent(_ change: (inout MapRequest) -> Void) -> Bool {
            var other = request
            change(&other)
            return picture.isCurrent(for: other, snapshot, at: .zero)
        }
        #expect(isCurrent { _ in })
        #expect(isCurrent { $0.viewport = viewport.panned(by: CGSize(width: 90, height: 150)) })
        #expect(!isCurrent { $0.viewport = viewport.panned(by: CGSize(width: 120, height: 0)) })
        #expect(!isCurrent { $0.viewport = viewport.zoomed(by: 0.7, at: CGPoint(x: 200, y: 400)) })
        #expect(!isCurrent { $0.viewport = viewport.zoomed(by: 1.5, at: CGPoint(x: 200, y: 400)) })
        #expect(!isCurrent { $0.traffic.filter.isInDistress = true })
        #expect(!isCurrent { $0.traffic.pinnedAircraft = [.test] })
        #expect(!isCurrent { $0.traffic.includesGroundTraffic = true })
        #expect(!picture.isCurrent(for: request, .empty, at: .zero))
        #expect(!picture.isCurrent(for: request, snapshot, at: Timestamp(seconds: 60)))
    }
}
