import Foundation
import NearbyAircraftCore
import Observation

/// What the user aims at when they hold the device up to the sky.
@MainActor @Observable
public final class SightModel {
    /// The aircraft in the middle of the sight.
    public private(set) var aimedAt: AircraftAddress?
    /// Whether the device knows how it is held.
    public private(set) var isReady = false
    public private(set) var isCompassAccurate = true
    public private(set) var camera = CameraState.off
    /// Whether the picture of the camera is behind the drawing.
    public var isCameraOn: Bool { camera == .on }

    /// How far the compass is off, as the user has corrected it.
    @ObservationIgnored private var compassCorrection: Degrees = 0
    /// How far magnetic north lies east of true north, as the traffic tells.
    @ObservationIgnored private var magneticVariation: Degrees = 0
    @ObservationIgnored private var landmarks: [SightSnapshot.Landmark] = []
    /// The aircraft that the user is looking for, or `nil` for the one that is the easiest to see.
    @ObservationIgnored var target: AircraftAddress?
    @ObservationIgnored private var guide: AircraftAddress?

    public let renderer = SightRenderer()
    @ObservationIgnored private let core: AircraftCore
    @ObservationIgnored private let services: any DeviceServices
    @ObservationIgnored private let cameraSetting: AsyncCurrentValue<Bool>

    /// Whether the user wants to see what the camera sees.
    var usesCamera: Bool {
        get { cameraSetting.value }
        set { if newValue != usesCamera { cameraSetting.send(newValue) } }
    }

    init(core: AircraftCore, services: any DeviceServices, usesCamera: Bool) {
        self.core = core
        self.services = services
        cameraSetting = AsyncCurrentValue(usesCamera)
    }

    /// Keeps the sight up to date while it is visible.
    public func run() async {
        services.startMotionUpdates(for: .sight)
        await withDiscardingTaskGroup { group in
            group.addTask { await self.observeBaseMap() }
            group.addTask { await self.updateAim() }
            group.addTask { await self.updateCamera() }
        }
        services.stopMotionUpdates(for: .sight)
        (isReady, aimedAt, guide) = (false, nil, nil)
    }

    private func updateCamera() async {
        var task: Task<Void, Never>?
        func stop() async {
            task?.cancel()
            await task?.value
            camera = .off
        }
        for await isWanted in cameraSetting.values {
            await stop()
            guard isWanted else { continue }
            task = core.environment.startMainTask { [self] in
                await services.runCamera { if $0 != camera { camera = $0 } }
            }
        }
        // The user has closed the sight.
        await stop()
    }

    /// - Parameter factor: More than 1 to see less, but larger.
    public func zoom(by factor: Double) { if isCameraOn { services.zoomCamera(by: factor) } }

    private var fieldOfView: Degrees {
        (isCameraOn ? services.cameraFieldOfView : nil) ?? SightProjection.standardFieldOfView
    }

    /// `nil` while the camera is off, or while it is not known how the user holds the device.
    var photoDirection: PhotoDirection? {
        guard isCameraOn, let attitude else { return nil }
        return PhotoDirection(attitude, fieldOfView: fieldOfView)
    }

    /// Has to run all the time, because the voice also needs to know where the user looks.
    func observeMagneticVariation() async {
        for await _ in core.scene.values {
            magneticVariation = core.ownScene?.magneticVariation ?? magneticVariation
        }
    }

    private func observeBaseMap() async {
        for await map in core.baseMap.values {
            guard let location = core.observedLocation else { continue }
            landmarks = Self.landmarks(around: location, towns: map?.towns ?? [])
        }
    }

    /// The largest towns and airports. In between, there is room for some more of them.
    private static func landmarks(around location: Coordinate, towns: [BaseMap.Town]) -> [SightSnapshot.Landmark] {
        let airports = Atlas.bundled.airports(around: location, radius: 25)
        let places =
            towns.prefix(4).map { ($0.name, $0.coordinate) }
            + airports.prefix(6).map { ($0.code.string, $0.coordinate) }
            + towns.dropFirst(4).prefix(12).map { ($0.name, $0.coordinate) }
        return places.compactMap { name, place in
            // The direction of something very close depends on the last few steps.
            guard location.distance(to: place) > 1.5 else { return nil }
            return SightSnapshot.Landmark(name: name, azimuth: location.bearing(to: place))
        }
    }

    // MARK: Aiming

    /// Where the user looks, clockwise from north, or `nil` if the device does not know it.
    var facing: Degrees? { attitude?.facing }

    private var attitude: DeviceAttitude? {
        services.attitude?.relativeToTrueNorth(magneticVariation).turned(by: compassCorrection)
    }

    private func updateAim() async {
        let clock = core.environment.clock
        repeat {
            let attitude = attitude
            if isReady != (attitude != nil) { isReady = attitude != nil }
            let isCompassAccurate = attitude?.isCompassAccurate ?? true
            if isCompassAccurate != self.isCompassAccurate { self.isCompassAccurate = isCompassAccurate }
            let scene = core.ownScene
            let elevation = scene?.groundElevation ?? 0
            let aircraft =
                scene?.flights.compactMap {
                    SightedAircraft($0, at: clock.now, observerAltitude: elevation)
                } ?? []
            let aimedAt = attitude.flatMap { aim(at: aircraft, $0) }
            if aimedAt != self.aimedAt { self.aimedAt = aimedAt }
            guide = guide(among: aircraft)
        } while (try? await clock.sleep(for: 0.1)) != nil
    }

    /// Returns the aircraft in the middle. The hand of the user trembles, so it does not change at once.
    private func aim(at aircraft: [SightedAircraft], _ attitude: DeviceAttitude) -> AircraftAddress? {
        // About as large as the circle in the middle, also if the user has zoomed in.
        let maximumAngle = fieldOfView / 9
        let angles = aircraft.map { aircraft -> (id: AircraftAddress, angle: Degrees) in
            let id = aircraft.track.address
            let cosine = aircraft.direction.dot(attitude.forward).clamped(to: -1...1)
            return (id, acos(cosine) / radiansPerDegree - (id == aimedAt ? maximumAngle / 2 : 0))
        }
        return angles.min { ($0.angle, $0.id) < ($1.angle, $1.id) }.flatMap { $0.angle < maximumAngle ? $0.id : nil }
    }

    private func guide(among aircraft: [SightedAircraft]) -> AircraftAddress? {
        if let target, aircraft.contains(where: { $0.track.address == target }) { return target }
        let highest = aircraft.max { $0.position.elevation < $1.position.elevation }
        return highest.flatMap { $0.position.elevation >= SkyScene.minimumElevation ? $0.track.address : nil }
    }

    /// Moves the sky sideways, because the user sees an aircraft or a landmark somewhere else than the compass says.
    ///
    /// - Parameter distance: On the screen, to the right.
    public func moveSky(by distance: Double, on screen: CGSize) {
        guard let attitude else { return }
        let projection = SightProjection(attitude, size: screen, fieldOfView: fieldOfView)
        let angle = atan(distance / projection.focalLength) / radiansPerDegree
        compassCorrection = signedDegrees(compassCorrection - angle)
    }

    // MARK: Drawing

    /// Returns what to draw at a point in time, or `nil` while it is not known how the user holds the device.
    func snapshot(at time: Timestamp, highlighted: AircraftAddress?, units: UnitSystem) -> SightSnapshot? {
        attitude.map { attitude in
            SightSnapshot(
                attitude: attitude,
                fieldOfView: fieldOfView,
                isOnPicture: isCameraOn,
                scene: core.ownScene,
                time: time,
                date: core.environment.clock.date(of: time),
                landmarks: landmarks,
                units: units,
                highlighted: highlighted,
                aimedAt: aimedAt,
                guide: aimedAt == nil || target != nil && target != aimedAt ? guide : nil
            )
        }
    }
}
