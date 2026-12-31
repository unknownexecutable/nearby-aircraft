import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Picture of a sound")
struct SoundPictureTests {
    /// Four miles to the west and two miles high.
    private static func heard(heading: Degrees?) -> HeardAircraft {
        HeardAircraft(
            track: Track(.test { ($0.heading, $0.groundSpeed, $0.type) = (heading, 360, "B738") }),
            time: Timestamp(seconds: 0),
            level: 60,
            position: LocalPoint(x: -4, y: 0),
            altitude: 2 * feetPerNauticalMile,
            delay: 24
        )
    }

    private let heard = Self.heard(heading: 90)

    /// Returns where the aircraft is.
    private func place(of heard: HeardAircraft, at progress: Double) throws -> CGPoint {
        let color = LineDrawing.Color.height(.feet(heard.altitude))
        let shapes = SoundPicture(of: heard).drawing(at: progress).shapes
        let symbol = try #require(shapes.last { $0.color == color && $0.style == .silhouette })
        let points = symbol.elements.compactMap(\.end)
        let (x, y) = (points.map(\.x), points.map(\.y))
        return CGPoint(
            x: (try #require(x.min()) + #require(x.max())) / 2,
            y: (try #require(y.min()) + #require(y.max())) / 2
        )
    }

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
        // It flies 2.4 of the 4 miles to the user.
        let scale = (SoundPicture.size.width - 68) / 4
        #expect(abs(try place(of: heard, at: 1).x - place(of: heard, at: 0).x - 2.4 * scale) < 1)
        #expect(try place(of: heard, at: 2) == place(of: heard, at: 1))
    }

    @Test("does not invent a direction for an aircraft without a heading")
    func leavesAircraftInPlace() throws {
        let heard = Self.heard(heading: nil)
        #expect(try place(of: heard, at: 1) == place(of: heard, at: 0))
        #expect(abs(SoundPicture(of: heard).flownDistance - 2.4) < 1e-9)
    }
}
