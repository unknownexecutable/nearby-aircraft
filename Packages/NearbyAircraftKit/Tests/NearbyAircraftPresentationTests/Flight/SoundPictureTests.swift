import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Picture of a sound")
struct SoundPictureTests {
    /// Four miles to the west and two miles high.
    private let heard = HeardAircraft(
        track: Track(.test { ($0.heading, $0.groundSpeed, $0.type) = (90, 360, "B738") }),
        time: Timestamp(seconds: 0),
        level: 60,
        position: LocalPoint(x: -4, y: 0),
        altitude: 2 * feetPerNauticalMile,
        delay: 24
    )

    /// Returns the outer ring of the sound.
    private func wave(at progress: Double) -> (center: CGPoint, radius: Double)? {
        let ring = SoundPicture(of: heard).drawing(at: progress).shapes.first {
            $0.color == .flash && $0.style == .line(width: 1.6)
        }
        let points = ring?.elements.compactMap(\.end) ?? []
        guard let left = points.map(\.x).min(), let right = points.map(\.x).max(), let y = points.first?.y else {
            return nil
        }
        return (CGPoint(x: (left + right) / 2, y: y), (right - left) / 2)
    }

    @Test("arrives at the user exactly at the end, and at the ground only after some time")
    func arrives() throws {
        #expect(wave(at: 0.3) == nil)
        let wave = try #require(wave(at: 1))
        let user = try #require(
            SoundPicture(of: heard).drawing(at: 1).shapes.first { $0.color == .ink && $0.style == .silhouette }
        )
        let x = user.elements.compactMap(\.end).map(\.x)
        let userX = (try #require(x.min()) + #require(x.max())) / 2
        #expect(abs(wave.center.x + wave.radius - userX) < 0.5)
    }

    @Test("shows how far the aircraft has flown in the meantime")
    func movesAircraft() throws {
        func place(at progress: Double) throws -> Double {
            let color = LineDrawing.Color.height(.feet(heard.altitude))
            let shapes = SoundPicture(of: heard).drawing(at: progress).shapes
            let symbol = try #require(shapes.last { $0.color == color && $0.style == .silhouette })
            let x = symbol.elements.compactMap(\.end).map(\.x)
            return (try #require(x.min()) + #require(x.max())) / 2
        }
        // It flies 2.4 of the 4 miles to the user.
        let scale = (SoundPicture.size.width - 68) / 4
        #expect(abs(try place(at: 1) - place(at: 0) - 2.4 * scale) < 1)
        #expect(try place(at: 2) == place(at: 1))
    }
}
