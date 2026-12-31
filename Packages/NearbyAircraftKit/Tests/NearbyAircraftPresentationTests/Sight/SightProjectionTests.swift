import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Sight projection")
struct SightProjectionTests {
    private static let screen = CGSize(width: 440, height: 956)

    private func projection(azimuth: Degrees, elevation: Degrees) -> SightProjection {
        SightProjection(DeviceAttitude(azimuth: azimuth, elevation: elevation), size: Self.screen, fieldOfView: 32)
    }

    private func isClose(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> Bool { (a - b).dot(a - b) < 1e-12 }

    @Test("reads the rotation matrix of Core Motion")
    func readsMatrix() {
        // Upright, and the user looks north through the device. Its right side then points east, which is minus west.
        let matrix = (SIMD3<Double>(0, -1, 0), SIMD3<Double>(0, 0, 1), SIMD3<Double>(-1, 0, 0))
        let portrait = DeviceAttitude(
            matrix: matrix,
            orientation: .portrait,
            isCompassAccurate: true,
            isMagnetic: false
        )
        #expect(isClose(portrait.right, SIMD3(1, 0, 0)))
        #expect(isClose(portrait.up, SIMD3(0, 0, 1)))
        #expect(isClose(portrait.forward, SIMD3(0, 1, 0)))
        // If the contents of the screen are turned, but not the device, the top of the screen is at its side.
        let landscape = DeviceAttitude(
            matrix: matrix,
            orientation: .landscapeRight,
            isCompassAccurate: true,
            isMagnetic: false
        )
        #expect(isClose(landscape.up, SIMD3(1, 0, 0)))
        #expect(isClose(landscape.right, SIMD3(0, 0, -1)))
        #expect(isClose(landscape.forward, portrait.forward))
    }

    @Test(
        "shows the same sky however the screen is turned",
        arguments: [DeviceAttitude.ScreenOrientation.portrait, .landscapeLeft, .landscapeRight]
    )
    func supportsOrientations(orientation: DeviceAttitude.ScreenOrientation) {
        let attitude = DeviceAttitude(azimuth: 200, elevation: 25, orientation: orientation)
        #expect(isClose(attitude.forward, SIMD3(azimuth: 200, elevation: 25)))
        #expect(isClose(attitude.right, SIMD3(azimuth: 290, elevation: 0)))
        #expect(attitude.up.z > 0)
    }

    @Test("puts what the user looks at in the middle, and what is beside it at the right distance")
    func projectsDirections() throws {
        let projection = projection(azimuth: 120, elevation: 0)
        let middle = try #require(projection.point(toward: SIMD3(azimuth: 120, elevation: 0)))
        #expect(hypot(middle.x - 220, middle.y - 478) < 1e-9)
        let right = try #require(projection.point(toward: SIMD3(azimuth: 130, elevation: 0)))
        #expect(abs(right.x - 220 - projection.focalLength * tan(10 * Double.pi / 180)) < 1e-9)
        let above = try #require(projection.point(toward: SIMD3(azimuth: 120, elevation: 32)))
        #expect(abs(above.y) < 1e-9, "The edge of the screen")
        #expect(projection.point(toward: SIMD3(azimuth: 300, elevation: 0)) == nil)
    }

    @Test("follows the user when they correct the compass")
    func turns() {
        let attitude = DeviceAttitude(azimuth: 350, elevation: 30).turned(by: 20)
        #expect(isClose(attitude.forward, SIMD3(azimuth: 10, elevation: 30)))
        #expect(isClose(attitude.right, SIMD3(azimuth: 100, elevation: 0)))
    }

    @Test("tells how far the user has to turn, and to which side")
    func findsWay() {
        let projection = projection(azimuth: 0, elevation: 0)
        let left = projection.turn(toward: SIMD3(azimuth: -40, elevation: 0))
        #expect(abs(left.angle - 40) < 1e-9)
        #expect(left.direction.x < -0.999)
        let up = projection.turn(toward: SIMD3(azimuth: 0, elevation: 70))
        #expect(abs(up.angle - 70) < 1e-9)
        #expect(up.direction.y < -0.999)
        #expect(abs(projection.turn(toward: SIMD3(azimuth: 180, elevation: 0)).angle - 180) < 1e-9)
    }

    @Test("draws lines only where they are visible")
    func clipsLines() {
        let circle = stride(from: 0.0, through: 360, by: 3).map { SIMD3<Double>(azimuth: $0, elevation: 10) }
        let points = projection(azimuth: 90, elevation: 10).line(through: circle).compactMap(\.end)
        #expect((8...14).contains(points.count), "About 30 degrees of the horizon fit on the screen.")
        #expect(points.allSatisfy { (-60...500).contains($0.x) })
        #expect(projection(azimuth: 90, elevation: 80).line(through: circle).isEmpty)
    }

    @Test("turns the model of an aircraft into the direction of its flight")
    func drawsModel() throws {
        let track = Track(.test { $0.type = "B738" })
        let model = AircraftModel(of: track)
        func size(of outline: [LineDrawing.Element]) -> CGSize {
            let points = outline.compactMap(\.end)
            let (xs, ys) = (points.map(\.x), points.map(\.y))
            return CGSize(width: (xs.max() ?? 0) - (xs.min() ?? 0), height: (ys.max() ?? 0) - (ys.min() ?? 0))
        }
        func outlines(heading: Degrees, bankAngle: Degrees = 0) -> [CGSize] {
            let projection = projection(azimuth: 0, elevation: 0)
            return model.outlines(
                in: projection,
                toward: SIMD3(azimuth: 0, elevation: 0),
                AircraftModel.Pose(heading: heading, climbAngle: 0, bankAngle: bankAngle),
                size: 100
            ).map(size)
        }
        // From the side, only the fuselage and the fin are visible.
        let passing = outlines(heading: 90)
        #expect(passing[0].height < 1)
        #expect(abs(passing[1].width - 100) < 2)
        #expect((15...30).contains(passing[1].height))
        // From behind, there is a line with the length of the wings.
        let leaving = outlines(heading: 0)
        #expect(leaving[0].width > 80)
        #expect(leaving[0].height < 1)
        #expect(leaving[1].width < 1)
        // In a turn, the wings are tilted.
        #expect(outlines(heading: 0, bankAngle: 30)[0].height > 40)
    }
}
