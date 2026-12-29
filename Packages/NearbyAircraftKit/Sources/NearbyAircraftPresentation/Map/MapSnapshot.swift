import Foundation
import NearbyAircraftCore

/// Everything that is needed to draw the map at a point in time, on any thread.
public struct MapSnapshot: Sendable {
    enum Traffic: Sendable {
        case live(MapPicture, Timestamp)
        case recorded(TrafficRecording, Date, TrafficSelection)
    }

    public let viewport: MapViewport
    /// The contents of the visible area. While a new background is created, it can be the one of another area.
    let currentBackground: MapBackground?
    /// `nil` if it is not loaded yet, or if the map shows too large an area for it.
    public let baseMap: BaseMap?
    /// `nil` if there is none yet.
    let traffic: Traffic?
    public let selection: AircraftAddress?
    /// The path of the selected aircraft up to its symbol.
    public let trail: [Coordinate]

    /// The background that extends to the edges of the map, even if it only is that of the whole world.
    public var background: MapBackground {
        if let currentBackground, currentBackground.contains(viewport) { currentBackground } else { .world }
    }

    public var frame: MapFrame? {
        switch traffic {
        case nil: nil
        case .live(let picture, let time): MapFrame(of: picture, in: viewport, at: time)
        case .recorded(let recording, let date, let shownTraffic):
            MapFrame(of: recording, in: viewport, at: date, shownTraffic)
        }
    }

    public var places: [MapPlace] { currentBackground.map { viewport.places(on: $0, baseMap) } ?? [] }
}
