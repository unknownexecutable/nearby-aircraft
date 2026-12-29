import Foundation
import NearbyAircraftCore

/// Moves the map: with the fingers of the user, a little further after they have left the screen, to other places, and with an
/// aircraft that stays in the center.
struct MapCamera: Sendable {
    private enum Motion {
        case glide(MapGlide, start: Timestamp)
        case flight(MapFlight, start: Timestamp)
    }

    /// The aircraft that stays in the center until the user moves the map.
    private(set) var followedAircraft: AircraftAddress?

    /// Where the map is without a motion. While it follows an aircraft, only the scale and the size count.
    private var restingViewport: MapViewport
    private var motion: Motion?
    /// `nil` until there is a picture with the followed aircraft.
    private var followedPath: FollowedPath?

    init(_ viewport: MapViewport) { restingViewport = viewport }

    func viewport(at time: Timestamp) -> MapViewport {
        let aircraft = followedPath?.position(at: time)
        switch motion {
        case .glide(let glide, let start): return glide.viewport(after: time - start)
        case .flight(let flight, let start):
            let viewport = flight.viewport(after: time - start)
            guard let aircraft else { return viewport }
            // The aircraft moves on in the meantime. The map gradually takes that into account, and arrives where it is then.
            let progress = min(1, (time - start) / flight.duration)
            let (expected, actual) = (viewport.point(of: flight.end.center), viewport.point(of: aircraft))
            return viewport.panned(
                by: CGSize(width: (expected.x - actual.x) * progress, height: (expected.y - actual.y) * progress)
            )
        case nil: return aircraft.map { restingViewport.centered(at: $0) } ?? restingViewport
        }
    }

    /// Where the map comes to rest. Traffic for the way there would arrive too late to be seen.
    func destination(at time: Timestamp) -> MapViewport {
        let end =
            switch motion {
            case .glide(let glide, _): glide.end
            case .flight(let flight, _): flight.end
            case nil: restingViewport
            }
        return followedPath.map { end.centered(at: $0.position(at: time)) } ?? end
    }

    /// When the current motion ends, or `nil` if the map rests or only follows an aircraft.
    func endOfMotion(at time: Timestamp) -> Timestamp? {
        let end: Timestamp? =
            switch motion {
            case .glide(let glide, let start): start + glide.duration
            case .flight(let flight, let start): start + flight.duration
            case nil: nil
            }
        return end.flatMap { $0 > time ? $0 : nil }
    }

    // MARK: Gestures

    /// Stops a motion when a finger touches the map.
    mutating func stop(at time: Timestamp) {
        let isMoving = endOfMotion(at: time) != nil
        restingViewport = viewport(at: time)
        motion = nil
        // On the way to an aircraft, the map would jump there. If it only zooms, the aircraft already is in the center.
        if isMoving, !isFollowedAircraftCentered(at: time) { (followedAircraft, followedPath) = (nil, nil) }
    }

    /// Ends every motion, also that with an aircraft.
    mutating func stopFollowing(at time: Timestamp) {
        stop(at: time)
        (followedAircraft, followedPath) = (nil, nil)
    }

    mutating func pan(by translation: CGSize, at time: Timestamp) {
        stopFollowing(at: time)
        restingViewport = restingViewport.panned(by: translation)
    }

    /// - Parameter anchor: The point on the screen that keeps its location, unless an aircraft stays in the center.
    mutating func zoom(by factor: Double, around anchor: CGPoint, at time: Timestamp) {
        stop(at: time)
        restingViewport = restingViewport.zoomed(by: factor, at: followedAircraft == nil ? anchor : center)
    }

    /// Doubles the scale after a double tap.
    ///
    /// - Parameter anchor: As for ``zoom(by:around:at:)``.
    mutating func zoomIn(around anchor: CGPoint, at time: Timestamp, isAnimated: Bool) {
        let (aircraft, path) = (followedAircraft, followedPath)
        let end = destination(at: time).zoomed(by: 2, at: aircraft == nil ? anchor : center)
        move(to: end, at: time, isAnimated: isAnimated)
        (followedAircraft, followedPath) = (aircraft, path)
    }

    private func isFollowedAircraftCentered(at time: Timestamp) -> Bool {
        guard let position = followedPath?.position(at: time) else { return false }
        let point = restingViewport.point(of: position)
        return hypot(point.x - center.x, point.y - center.y) < 20
    }

    private var center: CGPoint {
        CGPoint(x: restingViewport.size.width / 2, y: restingViewport.size.height / 2)
    }

    /// Lets the map glide on after a pan, like every scroll view.
    ///
    /// - Parameter velocity: In points per second.
    mutating func glide(with velocity: CGSize, at time: Timestamp) {
        stopFollowing(at: time)
        guard let glide = MapGlide(from: restingViewport, velocity: velocity) else { return }
        motion = .glide(glide, start: time)
    }

    // MARK: Destinations

    /// Moves the map to another place.
    ///
    /// - Parameter isAnimated: `false` if the user prefers reduced motion.
    mutating func move(to viewport: MapViewport, at time: Timestamp, isAnimated: Bool = true) {
        stopFollowing(at: time)
        let end = viewport.resized(to: restingViewport.size)
        if isAnimated {
            motion = .flight(MapFlight(from: restingViewport, to: end), start: time)
        } else {
            restingViewport = end
        }
    }

    /// Moves the map to an aircraft and then with it.
    mutating func follow(_ track: Track, at time: Timestamp, isAnimated: Bool = true) {
        move(to: viewport(at: time).centered(at: track.position(at: time)), at: time, isAnimated: isAnimated)
        followedAircraft = track.address
    }

    /// Adopts the latest prediction for the followed aircraft. The map stops if the aircraft has disappeared.
    mutating func update(with picture: MapPicture, at time: Timestamp) {
        guard let followedAircraft else { return }
        if let aircraft = picture.aircraft.first(where: { $0.id == followedAircraft }) {
            followedPath = FollowedPath(trajectory: aircraft.trajectory, projection: picture.projection)
        } else if followedPath != nil {
            stopFollowing(at: time)
        }
    }

    /// Adapts to a new size of the screen, and ends a motion at its destination.
    mutating func resize(to size: CGSize, at time: Timestamp) {
        guard size != restingViewport.size else { return }
        restingViewport = destination(at: time).resized(to: size)
        motion = nil
    }
}

private struct FollowedPath {
    let trajectory: Trajectory
    let projection: MercatorProjection

    func position(at time: Timestamp) -> Coordinate {
        projection.coordinate(of: (trajectory.point(at: time) ?? trajectory.end).position)
    }
}

/// The motion of the map after a pan, with the same deceleration as in a scroll view.
private struct MapGlide {
    let start: MapViewport
    let end: MapViewport
    let duration: Seconds
    private let translation: CGSize

    /// `UIScrollView.DecelerationRate.normal` is 0.998 per millisecond.
    private static let timeConstant: Seconds = 0.5

    /// Returns `nil` if the velocity is too low.
    init?(from start: MapViewport, velocity: CGSize) {
        translation = CGSize(width: velocity.width * Self.timeConstant, height: velocity.height * Self.timeConstant)
        // The last half point is not visible.
        duration = Self.timeConstant * log(hypot(translation.width, translation.height) / 0.5)
        guard duration > 0, duration.isFinite else { return nil }
        self.start = start
        end = start.panned(by: translation)
    }

    func viewport(after elapsed: Seconds) -> MapViewport {
        guard elapsed < duration else { return end }
        let progress = (1 - exp(-elapsed / Self.timeConstant)) / (1 - exp(-duration / Self.timeConstant))
        return start.panned(by: CGSize(width: translation.width * progress, height: translation.height * progress))
    }
}
