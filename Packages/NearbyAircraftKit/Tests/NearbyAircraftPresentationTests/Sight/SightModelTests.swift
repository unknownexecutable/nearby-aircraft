import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Sight", .onSimulatedPhone)
struct SightModelTests {
    private static let screen = CGSize(width: 440, height: 956)
    /// Two aircraft that circle, one in the north and one in the east. Both are about 20 degrees above the horizon.
    private let phone: SimulatedPhone
    private let north = AircraftAddress(rawValue: 0xA00001)
    private let east = AircraftAddress(rawValue: 0xA00002)

    init() throws {
        func aircraft(_ address: UInt32, latitude: Degrees, longitude: Degrees) -> SimulatedAircraft {
            SimulatedAircraft(
                address: AircraftAddress(rawValue: address),
                callsign: ShortCode("UAL\(address % 100)"),
                start: Coordinate(clampingLatitude: latitude, longitude: longitude),
                heading: 0,
                groundSpeed: 60,
                altitude: 11_000,
                turnRate: 6
            )
        }
        phone = try SimulatedPhone(
            sky: SimulatedSky(
                aircraft: [
                    aircraft(0xA00001, latitude: 37.853, longitude: -122.42),
                    aircraft(0xA00002, latitude: 37.77, longitude: -122.315),
                ]
            )
        )
    }

    /// Opens the sight and runs `body` when there is traffic.
    private func withSight(_ body: @escaping @MainActor @Sendable (SightModel) async throws -> Void) throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            phone.app.openSight()
            try await phone.wait(1)
            try await body(phone.app.sight)
            phone.app.isSightShown = false
            try await phone.wait(1)
            #expect(phone.motionUses.isEmpty)
            #expect(phone.cameraUseCount == 0)
            #expect(!phone.app.sight.isReady)
            #expect(!phone.app.sight.isCameraOn)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("needs a compass")
    func needsCompass() throws {
        try withSight { [phone] sight in
            #expect(!sight.isReady)
            #expect(phone.app.sightSnapshot(at: phone.app.clock.now) == nil)
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 10, isCompassAccurate: false)
            try await phone.wait(1)
            #expect(sight.isReady)
            #expect(!sight.isCompassAccurate)
        }
    }

    @Test("finds the aircraft in the middle, and keeps it while the hand trembles")
    func findsAircraft() throws {
        try withSight { [phone, north, east] sight in
            phone.heldAttitude = DeviceAttitude(azimuth: 180, elevation: 20)
            try await phone.wait(1)
            #expect(sight.aimedAt == nil)
            let snapshot = try #require(phone.app.sightSnapshot(at: phone.app.clock.now))
            #expect(snapshot.guide != nil)

            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            #expect(sight.aimedAt == north)
            phone.heldAttitude = DeviceAttitude(azimuth: 4.5, elevation: 20)
            try await phone.wait(1)
            #expect(sight.aimedAt == north)
            phone.heldAttitude = DeviceAttitude(azimuth: 90, elevation: 20)
            try await phone.wait(1)
            #expect(sight.aimedAt == east)
        }
    }

    @Test("shows the way to the aircraft that the user is looking for")
    func guidesUser() throws {
        try withSight { [phone, north, east] _ in
            let app = phone.app
            app.openSight(for: east)
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            let snapshot = try #require(app.sightSnapshot(at: app.clock.now))
            #expect(snapshot.aimedAt == north)
            #expect(snapshot.guide == east)
            phone.heldAttitude = DeviceAttitude(azimuth: 90, elevation: 20)
            try await phone.wait(1)
            #expect(app.sightSnapshot(at: app.clock.now)?.guide == nil)
        }
    }

    @Test("finds aircraft without the permission for the location, if the user has chosen a place")
    func usesMagneticNorth() throws {
        try phone.run { [phone] in
            phone.location = .denied
            phone.app.settings.core.fixedLocation = .sanFrancisco
            // The autopilots of these tell that magnetic north is 13 degrees east of true north.
            let projection = LocalProjection(center: .sanFrancisco)
            for index in 0..<6 {
                var aircraft = SimulatedAircraft(
                    address: AircraftAddress(rawValue: 0xA10000 + UInt32(index)),
                    callsign: ShortCode("SWA\(index)"),
                    start: projection.coordinate(of: LocalPoint(x: Double(index), y: 18)),
                    heading: 90,
                    groundSpeed: 400,
                    altitude: 5000
                )
                aircraft.selectedHeading = 77
                phone.device.network.sky.aircraft.append(aircraft)
            }
        }
        try withSight { [phone, north] sight in
            phone.heldAttitude = DeviceAttitude(azimuth: -13, elevation: 20, isMagnetic: true)
            try await phone.wait(1)
            #expect(sight.aimedAt == north)
            #expect(try #require(sight.photoDirection).isMagnetic == false)
        }
    }

    // MARK: Camera

    @Test("closes while the user does something else for a long time, so that the camera does not start by itself")
    func closesAfterPause() throws {
        try withSight { [phone] _ in
            phone.leaveApp()
            try await phone.wait(60)
            phone.openApp()
            #expect(phone.app.isSightShown)
            phone.leaveApp()
            try await phone.wait(3600)
            phone.openApp()
            #expect(!phone.app.isSightShown)
            phone.leaveApp()
            try await phone.wait(3600)
            // A notification opens it.
            phone.onOpen(.sight(nil), nil)
            phone.openApp()
            #expect(phone.app.isSightShown)
        }
    }

    @Test("follows the zoom of the camera")
    func followsZoom() throws {
        try withSight { [phone, north] sight in
            #expect(sight.isCameraOn)
            // The aircraft is three degrees beside the middle.
            phone.heldAttitude = DeviceAttitude(azimuth: 3, elevation: 20)
            try await phone.wait(1)
            #expect(sight.aimedAt == north)
            #expect(phone.app.sightSnapshot(at: phone.app.clock.now)?.fieldOfView == 35)
            sight.zoom(by: 5)
            try await phone.wait(1)
            #expect(sight.aimedAt == nil)
            #expect(phone.app.sightSnapshot(at: phone.app.clock.now)?.fieldOfView == 7)
        }
    }

    @Test("works without the camera, if the user does not allow or want it")
    func worksWithoutCamera() throws {
        try phone.run { [phone] in phone.camera = .denied }
        try withSight { [phone] sight in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            #expect(sight.camera == .denied)
            #expect(phone.app.sightSnapshot(at: phone.app.clock.now)?.fieldOfView == 32)
            phone.camera = .on
            phone.app.settings.usesCamera = false
            try await phone.wait(1)
            phone.app.settings.usesCamera = true
            try await phone.wait(1)
            #expect(sight.isCameraOn)
            phone.app.settings.usesCamera = false
            try await phone.wait(1)
            #expect(sight.camera == .off)
            #expect(phone.cameraUseCount == 0)
        }
    }

    @Test("continues without the camera while a call needs it")
    func survivesInterruption() throws {
        try withSight { [phone, north] sight in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            phone.camera = .unavailable
            try await phone.wait(1)
            #expect(sight.camera == .unavailable)
            #expect(sight.aimedAt == north)
            #expect(phone.app.sightSnapshot(at: phone.app.clock.now)?.isOnPicture == false)
            phone.camera = .on
            try await phone.wait(1)
            #expect(sight.isCameraOn)
        }
    }

    @Test("lets the user correct the compass")
    func correctsCompass() throws {
        try withSight { [phone, north] sight in
            // The compass is wrong by 12 degrees, so the aircraft appears too far on the left.
            phone.heldAttitude = DeviceAttitude(azimuth: 12, elevation: 20)
            try await phone.wait(1)
            #expect(sight.aimedAt == nil)
            let projection = SightProjection(
                DeviceAttitude(azimuth: 12, elevation: 20),
                size: Self.screen,
                fieldOfView: 35
            )
            sight.moveSky(by: projection.focalLength * tan(12 * Double.pi / 180), on: Self.screen)
            try await phone.wait(1)
            #expect(sight.aimedAt == north)
        }
    }

    // MARK: Drawing

    private func frame(azimuth: Degrees, isOnPicture: Bool) throws -> SightFrame {
        let snapshot = Locked<SightSnapshot?>(nil)
        try withSight { [phone] _ in
            phone.heldAttitude = DeviceAttitude(azimuth: azimuth, elevation: 20)
            phone.app.settings.usesCamera = isOnPicture
            try await phone.wait(1)
            let current = phone.app.sightSnapshot(at: phone.app.clock.now)
            snapshot.withLock { $0 = current }
        }
        return SightRenderer().frame(
            of: try #require(snapshot.value),
            size: Self.screen,
            SightCaptions(sun: "Sun", sunWarning: "Do not look at it", moon: "Moon")
        )
    }

    @Test("draws the aircraft in the middle, and only the closest one in red")
    func drawsAircraft() throws {
        let frame = try frame(azimuth: 0, isOnPicture: false)
        let silhouettes = frame.drawing.shapes.filter { $0.style == .silhouette }
        // The wings and the fin.
        #expect(silhouettes.count == 2)
        let points = silhouettes.flatMap(\.elements).compactMap(\.end)
        #expect(points.allSatisfy { hypot($0.x - 220, $0.y - 478) < 80 })
        #expect(Set(silhouettes.map(\.color)).count == 1)
        #expect(!silhouettes.contains { $0.color == .ink })
    }

    @Test("draws where the aircraft will be within the next minute", arguments: [false, true])
    func drawsCourse(isOnPicture: Bool) throws {
        let drawing = try frame(azimuth: 0, isOnPicture: isOnPicture).drawing
        let course = try #require(
            drawing.shapes.first { shape in
                shape.style == .line(width: 0.8) && shape.color == (isOnPicture ? .phosphor : .flash)
                    && shape.opacity == 0.5
            }
        )
        let points = course.elements.compactMap(\.end)
        #expect(points.count > 8)
        #expect(points.allSatisfy { hypot($0.x - 220, $0.y - 478) < 200 })
        // The wings and the fin or, in the picture, the corners around them.
        let symbol = drawing.shapes.filter { shape in
            isOnPicture ? shape.elements.count == 12 && shape.color != .background : shape.style == .silhouette
        }.flatMap(\.elements).compactMap(\.end)
        let start = try #require(points.first)
        let isInSymbol =
            symbol.contains { $0.x < start.x } && symbol.contains { $0.x > start.x }
            && symbol.contains { $0.y < start.y } && symbol.contains { $0.y > start.y }
        #expect(isInSymbol != isOnPicture, "In the picture, the line does not cover the aircraft.")
    }

    @Test("does not cover the aircraft in the picture of the camera, and is visible in front of a bright one")
    func drawsOnPicture() throws {
        let drawing = try frame(azimuth: 0, isOnPicture: true).drawing
        #expect(!drawing.shapes.contains { $0.style == .silhouette })
        let corners = try #require(drawing.shapes.first { $0.elements.count == 12 && $0.color != .background })
        #expect(corners.elements.compactMap(\.end).allSatisfy { (10...60).contains(hypot($0.x - 220, $0.y - 478)) })
        let shadow = try #require(drawing.shapes.first { $0.color == .background && $0.elements == corners.elements })
        #expect(shadow.opacity > 0.5)
    }
}
