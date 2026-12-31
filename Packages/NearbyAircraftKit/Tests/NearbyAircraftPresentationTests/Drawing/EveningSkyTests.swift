import NearbyAircraftCore
import Testing

@testable import NearbyAircraftPresentation

@Suite("Colors of the evening sky")
struct EveningSkyTests {
    @Test("go from amber at the horizon to blue at the zenith")
    func goesFromAmberToBlue() {
        let (horizon, zenith) = (EveningSky.color(at: 0), EveningSky.color(at: 1))
        #expect(horizon.x > horizon.y && horizon.y > horizon.z)
        #expect(zenith.z > zenith.y && zenith.y > zenith.x)
    }

    @Test("blend into each other without a step")
    func blends() {
        for position in stride(from: 0, to: 1, by: 0.01) {
            let difference = EveningSky.color(at: position + 0.01) - EveningSky.color(at: position)
            #expect(max(abs(difference.x), abs(difference.y), abs(difference.z)) < 0.03, "\(position)")
        }
    }

    @Test("stay the same beyond their ends")
    func endsAtTheZenith() {
        #expect(EveningSky.color(at: -3) == EveningSky.color(at: 0))
        #expect(EveningSky.color(at: 7) == EveningSky.color(at: 1))
    }

    @Test("tell how high an aircraft is")
    func followsAltitude() {
        #expect(EveningSky.position(of: -200) == 0)
        #expect(EveningSky.position(of: 10_000) == 0.25)
        #expect(EveningSky.position(of: 60_000) == 1)
        #expect(LineDrawing.Color.height(.ground) == .evening(0))
    }
}
