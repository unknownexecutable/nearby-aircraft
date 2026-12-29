import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Map camera")
struct MapCameraTests {
    private let size = CGSize(width: 400, height: 800)
    private let start: MapViewport
    private var camera: MapCamera

    init() {
        start = MapViewport(around: .sanFrancisco, radius: 40, size: size)
        camera = MapCamera(start)
    }

    private func time(_ seconds: Seconds) -> Timestamp { Timestamp(seconds: seconds) }

    /// Returns how far the center of one viewport is from the center of another on the screen.
    private func distance(_ a: MapViewport, _ b: MapViewport) -> Double {
        let point = a.point(of: b.center)
        return hypot(point.x - size.width / 2, point.y - size.height / 2)
    }

    // MARK: Gestures

    @Test("glides on after a pan with the speed of the finger, and comes to rest at its destination")
    mutating func glides() {
        camera.pan(by: CGSize(width: 50, height: 0), at: time(0))
        let released = camera.viewport(at: time(0))
        #expect(abs(distance(start, released) - 50) < 0.01)
        camera.glide(with: CGSize(width: 600, height: 800), at: time(0))

        #expect(camera.endOfMotion(at: time(0.1)) != nil)
        #expect(abs(distance(released, camera.viewport(at: time(0.01))) - 10) < 0.5, "1000 points per second")
        #expect(abs(distance(released, camera.destination(at: time(0))) - 500) < 2)
        var last = 0.0
        for step in 1...40 {
            let covered = distance(released, camera.viewport(at: time(Double(step) * 0.1)))
            #expect(covered >= last)
            last = covered
        }
        #expect(camera.endOfMotion(at: time(4)) == nil)
        #expect(camera.viewport(at: time(4)) == camera.destination(at: time(0)))
    }

    @Test("does not glide after a slow pan")
    mutating func ignoresSlowPan() {
        camera.glide(with: CGSize(width: 0.5, height: 0), at: time(0))
        #expect(camera.endOfMotion(at: time(0)) == nil)
        #expect(camera.destination(at: time(0)) == start)
    }

    @Test("stops where it is when a finger touches it")
    mutating func stops() {
        camera.glide(with: CGSize(width: 1000, height: 0), at: time(0))
        let expected = camera.viewport(at: time(0.2))
        camera.stop(at: time(0.2))
        #expect(camera.viewport(at: time(5)) == expected)
        #expect(camera.destination(at: time(0)) == expected)
    }

    @Test("keeps the location between the fingers while they zoom")
    mutating func zooms() {
        let anchor = CGPoint(x: 100, y: 300)
        let location = start.coordinate(at: anchor)
        camera.zoom(by: 2.5, around: anchor, at: time(0))
        let viewport = camera.viewport(at: time(0))
        #expect(abs(viewport.pointsPerDegree / start.pointsPerDegree - 2.5) < 1e-9)
        #expect(hypot(viewport.point(of: location).x - anchor.x, viewport.point(of: location).y - anchor.y) < 1e-6)
    }

    // MARK: Following

    /// Returns a picture of an aircraft that flies north, 100 miles away from the start.
    private func picture(at time: Timestamp) -> (Track, MapPicture) {
        let report = PositionReport.test(at: Coordinate(clampingLatitude: 38.2, longitude: -120.4)) { $0.heading = 0 }
        let snapshot = TrackSnapshot(of: [report])
        let viewport = MapViewport(around: .sanFrancisco, radius: 200, size: size)
        return (Track(report), MapPicture(for: MapRequest(viewport: viewport), of: snapshot, at: time))
    }

    /// Returns where the aircraft is on the screen.
    private func position(of picture: MapPicture, at time: Timestamp) throws -> CGPoint {
        try #require(MapFrame(of: picture, in: camera.viewport(at: time), at: time).symbols.first).position
    }

    @Test("flies to an aircraft and then keeps it in the center, also when the user zooms", arguments: [true, false])
    mutating func follows(isAnimated: Bool) throws {
        let (track, picture) = picture(at: time(0))
        camera.follow(track, at: time(0), isAnimated: isAnimated)
        camera.update(with: picture, at: time(0))
        #expect(camera.followedAircraft == track.address)
        if isAnimated { #expect(camera.viewport(at: time(0)) == start) }
        var last = camera.viewport(at: time(0))
        for step in 1...300 {
            let viewport = camera.viewport(at: time(Double(step) * 0.01))
            #expect(distance(last, viewport) < 60, "The map never jumps.")
            last = viewport
        }
        for seconds in [3.0, 20, 40] {
            let position = try position(of: picture, at: time(seconds))
            #expect(hypot(position.x - 200, position.y - 400) < 0.01)
            #expect(distance(camera.destination(at: time(seconds)), camera.viewport(at: time(seconds))) < 1e-6)
        }
        camera.zoom(by: 2, around: CGPoint(x: 10, y: 10), at: time(41))
        let position = try position(of: picture, at: time(50))
        #expect(hypot(position.x - 200, position.y - 400) < 0.01)
        #expect(abs(camera.viewport(at: time(50)).pointsPerDegree / start.pointsPerDegree - 2) < 0.01)
    }

    @Test("zooms in around the followed aircraft after a double tap", arguments: [true, false])
    mutating func zoomsInWhileFollowing(isAnimated: Bool) throws {
        let (track, picture) = picture(at: time(0))
        camera.follow(track, at: time(0), isAnimated: false)
        camera.update(with: picture, at: time(0))
        camera.zoomIn(around: CGPoint(x: 10, y: 10), at: time(5), isAnimated: isAnimated)
        #expect(camera.followedAircraft == track.address)
        let position = try position(of: picture, at: time(20))
        #expect(hypot(position.x - 200, position.y - 400) < 0.01)
        #expect(abs(camera.viewport(at: time(20)).pointsPerDegree / start.pointsPerDegree - 2) < 0.01)
    }

    @Test("still follows the aircraft if the user double-taps again before the map has zoomed in")
    mutating func zoomsInTwice() throws {
        let (track, picture) = picture(at: time(0))
        camera.follow(track, at: time(0), isAnimated: false)
        camera.update(with: picture, at: time(0))
        camera.zoomIn(around: .zero, at: time(5), isAnimated: true)
        // The finger touches the map before the app knows what it is going to do.
        camera.stop(at: time(5.2))
        #expect(camera.followedAircraft == track.address)
        camera.zoomIn(around: .zero, at: time(5.3), isAnimated: true)
        let position = try position(of: picture, at: time(20))
        #expect(hypot(position.x - 200, position.y - 400) < 0.01)
        #expect(camera.viewport(at: time(20)).pointsPerDegree / start.pointsPerDegree > 2)
    }

    @Test("stays where a finger stops it on the way to an aircraft")
    mutating func stopsOnTheWay() {
        let (track, picture) = picture(at: time(0))
        camera.follow(track, at: time(0))
        camera.update(with: picture, at: time(0))
        let viewport = camera.viewport(at: time(0.3))
        camera.stop(at: time(0.3))
        #expect(camera.followedAircraft == nil)
        #expect(camera.viewport(at: time(10)) == viewport)
    }

    @Test("continues from where the aircraft is when the user moves the map")
    mutating func panEndsFollowing() {
        let (track, picture) = picture(at: time(0))
        camera.follow(track, at: time(0), isAnimated: false)
        camera.update(with: picture, at: time(0))
        let viewport = camera.viewport(at: time(40))
        camera.pan(by: CGSize(width: 30, height: 40), at: time(40))
        #expect(camera.followedAircraft == nil)
        #expect(abs(distance(viewport, camera.viewport(at: time(40))) - 50) < 0.01)
        #expect(camera.viewport(at: time(60)) == camera.viewport(at: time(40)))
    }

    @Test("stops when the followed aircraft disappears")
    mutating func stopsWithoutAircraft() {
        let (track, picture) = picture(at: time(0))
        camera.follow(track, at: time(0), isAnimated: false)
        camera.update(with: picture, at: time(0))
        let viewport = camera.viewport(at: time(30))
        let empty = MapPicture(for: picture.request, of: TrackSnapshot(of: []), at: time(30))
        camera.update(with: empty, at: time(30))
        #expect(camera.followedAircraft == nil)
        #expect(camera.viewport(at: time(60)) == viewport)
    }

    // MARK: Destinations

    @Test("zooms out on the way to a distant place, and in again")
    mutating func flies() {
        let london = MapViewport(
            around: Coordinate(clampingLatitude: 51.5, longitude: -0.1),
            radius: 40,
            size: CGSize(width: 100, height: 100)
        )
        camera.move(to: london, at: time(0))
        #expect(camera.viewport(at: time(0)) == start)
        #expect(camera.destination(at: time(0)) == london.resized(to: size))
        let middle = camera.viewport(at: time(1.1))
        #expect(middle.pointsPerDegree < start.pointsPerDegree / 20)
        #expect(camera.endOfMotion(at: time(2)) != nil)
        #expect(camera.viewport(at: time(2.3)) == camera.destination(at: time(0)))
    }

    @Test("only zooms if the center stays the same", arguments: [0.2, 5])
    mutating func zoomsInPlace(factor: Double) {
        let middle = CGPoint(x: size.width / 2, y: size.height / 2)
        camera.move(to: start.zoomed(by: factor, at: middle), at: time(0), isAnimated: true)
        var last = start.pointsPerDegree
        for step in 1...30 {
            let viewport = camera.viewport(at: time(Double(step) * 0.1))
            #expect(distance(start, viewport) < 0.1)
            #expect(factor > 1 ? viewport.pointsPerDegree >= last : viewport.pointsPerDegree <= last)
            last = viewport.pointsPerDegree
        }
        #expect(abs(last / start.pointsPerDegree - factor) < 1e-9)
    }

    @Test("moves smoothly to any place at any scale")
    func fliesAnywhere() {
        var random = SeededGenerator(seed: 4)
        func randomViewport() -> MapViewport {
            MapViewport(
                center: Coordinate(
                    clampingLatitude: .random(in: -70...70, using: &random),
                    longitude: .random(in: -180...180, using: &random)
                ),
                pointsPerDegree: exp2(.random(in: 1...12, using: &random)),
                size: size
            )
        }
        for _ in 0..<200 {
            var camera = MapCamera(randomViewport())
            camera.move(to: randomViewport(), at: time(0))
            var last = camera.viewport(at: time(0))
            for step in 1...240 {
                let next = camera.viewport(at: time(Double(step) * 0.01))
                #expect(distance(last, next) < 60, "The map never jumps.")
                #expect((0.7...1.4).contains(next.pointsPerDegree / last.pointsPerDegree))
                last = next
            }
            #expect(last == camera.destination(at: time(0)))
        }
    }

    @Test("jumps to its destination if the user prefers reduced motion")
    mutating func reducesMotion() {
        let target = start.panned(by: CGSize(width: 5000, height: 0))
        camera.move(to: target, at: time(0), isAnimated: false)
        #expect(camera.viewport(at: time(0)) == target)
    }

    @Test("ends a motion at its destination when the screen is rotated")
    mutating func resizes() {
        camera.move(to: start.panned(by: CGSize(width: 900, height: 0)), at: time(0))
        let destination = camera.destination(at: time(0))
        camera.resize(to: CGSize(width: 800, height: 400), at: time(0))
        let viewport = camera.viewport(at: time(0.1))
        #expect(viewport.center == destination.center)
        #expect(viewport.size == CGSize(width: 800, height: 400))
    }
}
