import Foundation
import NearbyAircraftCore
import Synchronization

/// Creates the frames of the sight. SwiftUI asks for them on different threads.
public final class SightRenderer: Sendable {
    private let memory = Mutex(SightMemory())

    init() {}

    public func frame(of snapshot: SightSnapshot, size: CGSize, _ captions: SightCaptions) -> SightFrame {
        memory.withLock { SightFrame(of: snapshot, size: size, captions, memory: &$0) }
    }
}

/// What is kept from one frame to the next.
struct SightMemory {
    var textSides = SightTextSides()
    private var models: [ModelKey: AircraftModel] = [:]

    private struct ModelKey: Hashable {
        let type: ShortCode
        /// Tells more if the type is unknown.
        let airframe: Airframe
    }

    mutating func model(of track: Track) -> AircraftModel {
        let key = ModelKey(type: track.type, airframe: track.airframe)
        if let model = models[key] { return model }
        let model = AircraftModel(of: track)
        models[key] = model
        return model
    }
}

/// Remembers on which side of an aircraft its text is, so that it does not jump while the user moves the device.
struct SightTextSides {
    private enum Side: CaseIterable {
        case right
        case left
        case below
        case above
    }

    private var sides: [AircraftAddress: Side] = [:]

    /// Returns where a text covers nothing else, or `nil` if there is no such place.
    mutating func place(
        textOf id: AircraftAddress,
        _ size: CGSize,
        beside point: CGPoint,
        distance: Double,
        in grid: OccupancyGrid
    ) -> CGRect? {
        func frame(on side: Side) -> CGRect {
            let (left, top) = (point.x - size.width / 2, point.y - size.height / 2)
            let origin =
                switch side {
                case .right: CGPoint(x: point.x + distance, y: top)
                case .left: CGPoint(x: point.x - distance - size.width, y: top)
                case .below: CGPoint(x: left, y: point.y + distance)
                case .above: CGPoint(x: left, y: point.y - distance - size.height)
                }
            return CGRect(origin: origin, size: size)
        }
        let candidates = (sides[id].map { [$0] } ?? []) + Side.allCases
        guard let side = candidates.first(where: { grid.isFree(frame(on: $0)) }) else { return nil }
        sides[id] = side
        return frame(on: side)
    }
}
