import Foundation
import NearbyAircraftCore

/// An animation from one viewport to another. If they are far apart, the map zooms out on the way.
///
/// The path is from "Smooth and efficient zooming and panning" by Jarke J. van Wijk and Wim A. A. Nuij (2003). On it, the
/// picture appears to change at a constant speed.
struct MapFlight: Sendable {
    let start: MapViewport
    let end: MapViewport
    let duration: Seconds

    /// The center of the end on the screen of the start.
    private let target: CGPoint
    private let distance: Double
    /// The visible part of the map at the start, in points.
    private let startWidth: Double
    /// Called S and r₀ in the paper.
    private let pathLength: Double
    private let startParameter: Double

    /// Called ρ in the paper: how much the map zooms out. The authors found that people prefer this value.
    private static let curvature = 2.0.squareRoot()

    init(from start: MapViewport, to end: MapViewport) {
        self.start = start
        self.end = end
        target = start.point(of: end.center)
        distance = hypot(target.x - start.size.width / 2, target.y - start.size.height / 2)
        startWidth = min(start.size.width, start.size.height)
        let endWidth = startWidth * start.pointsPerDegree / end.pointsPerDegree
        if distance < 1 {
            startParameter = 0
            pathLength = abs(log(endWidth / startWidth)) / Self.curvature
        } else {
            let curvature2 = Self.curvature * Self.curvature
            let difference = endWidth * endWidth - startWidth * startWidth
            let height = curvature2 * curvature2 * distance * distance
            startParameter = -asinh((difference + height) / (2 * startWidth * curvature2 * distance))
            let endParameter = -asinh((difference - height) / (2 * endWidth * curvature2 * distance))
            pathLength = (endParameter - startParameter) / Self.curvature
        }
        duration = (pathLength * 0.35).clamped(to: 0.35...2.2)
    }

    func viewport(after elapsed: Seconds) -> MapViewport {
        guard elapsed > 0 else { return start }
        guard elapsed < duration else { return end }
        let time = elapsed / duration
        // Accelerates and decelerates smoothly.
        let progress = time * time * time * (time * (6 * time - 15) + 10)
        guard distance >= 1 else {
            let ratio = end.pointsPerDegree / start.pointsPerDegree
            return viewport(progress: progress, scale: start.pointsPerDegree * pow(ratio, progress))
        }
        let parameter = Self.curvature * progress * pathLength + startParameter
        let position =
            startWidth / (Self.curvature * Self.curvature)
            * (cosh(startParameter) * tanh(parameter) - sinh(startParameter))
        let scale = start.pointsPerDegree * cosh(parameter) / cosh(startParameter)
        return viewport(progress: position / distance, scale: scale)
    }

    /// - Parameter progress: The part of the distance that has been covered.
    private func viewport(progress: Double, scale: Double) -> MapViewport {
        let center = CGPoint(x: start.size.width / 2, y: start.size.height / 2)
        let point = CGPoint(
            x: center.x + (target.x - center.x) * progress,
            y: center.y + (target.y - center.y) * progress
        )
        return MapViewport(center: start.coordinate(at: point), pointsPerDegree: scale, size: start.size)
    }
}
