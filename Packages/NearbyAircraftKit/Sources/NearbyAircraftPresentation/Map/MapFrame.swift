import Foundation
import NearbyAircraftCore

extension MapViewport {
    /// The time in which a fast aircraft moves by a quarter of a pixel. More frames would look the same and need more energy.
    public var frameInterval: Seconds {
        let (speed, pixelsPerPoint): (Knots, Double) = (600, 3)
        return (milesPerPoint / pixelsPerPoint / 4 / speed * 3600).clamped(to: 1 / 60...0.5)
    }
}

/// The aircraft where they appear on the screen at a point in time. A renderer creates one for every frame.
public struct MapFrame: Sendable {
    public struct Symbol: Sendable, Identifiable {
        public let track: Track
        public let position: CGPoint
        public let heading: Degrees

        public var id: AircraftAddress { track.address }
        /// From 0 on the ground to 1 as high as airliners fly. `nil` if it is unknown.
        public var height: Double? {
            track.altitude.isGround ? 0 : track.altitude.feet.map(EveningSky.position)
        }
    }

    /// The most important ones are last, so that they are drawn on top of the others.
    public let symbols: [Symbol]

    /// Symbols are drawn up to this distance from the edge of the screen, so that they do not disappear abruptly.
    private static let margin = 20.0

    private init(_ aircraft: some Sequence<(track: Track, point: TrajectoryPoint, position: CGPoint)>, in size: CGSize)
    {
        let bounds = CGRect(origin: .zero, size: size).insetBy(dx: -Self.margin, dy: -Self.margin)
        symbols = aircraft.compactMap { track, point, position in
            guard bounds.contains(position) else { return nil }
            return Symbol(track: track, position: position, heading: point.heading)
        }
    }

    init(of picture: MapPicture, in viewport: MapViewport, at time: Timestamp) {
        let placement = viewport.placement(of: picture.projection)
        self.init(
            picture.aircraft.lazy.compactMap { aircraft in
                aircraft.trajectory.point(at: time).map { (aircraft.track, $0, placement.point($0.position)) }
            },
            in: viewport.size
        )
    }

    init(of recording: TrafficRecording, in viewport: MapViewport, at date: Date, _ selection: TrafficSelection) {
        let placement = viewport.placement(of: recording.projection)
        self.init(
            recording.traffic(at: date, selection).lazy.map {
                ($0.track, $0.point, placement.point($0.point.position))
            },
            in: viewport.size
        )
    }

    public init(of scene: SkyScene, in viewport: MapViewport, at time: Timestamp) {
        self.init(
            // The closest ones are first in a scene.
            scene.flights.reversed().lazy.compactMap { flight in
                flight.trajectory.point(at: time).map { point in
                    (flight.track, point, viewport.point(of: scene.projection.coordinate(of: point.position)))
                }
            },
            in: viewport.size
        )
    }

    /// Returns the aircraft that the user has most likely meant with a tap.
    ///
    /// - Parameter tolerance: A finger covers more than a symbol, so the closest one within this distance counts.
    public func symbol(at point: CGPoint, tolerance: Double = 30) -> Symbol? {
        func distance(_ symbol: Symbol) -> Double { hypot(symbol.position.x - point.x, symbol.position.y - point.y) }
        guard let closest = symbols.min(by: { distance($0) < distance($1) }), distance(closest) <= tolerance else {
            return nil
        }
        return closest
    }
}
