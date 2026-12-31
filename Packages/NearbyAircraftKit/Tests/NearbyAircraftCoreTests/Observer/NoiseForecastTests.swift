import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore

@Suite("Noise forecast")
struct NoiseForecastTests {
    /// Returns the forecast for airliners that fly north and pass over the observer at 3,000 feet after some seconds.
    private func forecast(passingAfter times: [Seconds], above level: Double = 45) -> NoiseForecast {
        let projection = LocalProjection(center: .sanFrancisco)
        let reports = times.enumerated().map { index, time in
            let position = projection.coordinate(of: LocalPoint(x: 0, y: -time / 15))
            return PositionReport.test(AircraftAddress(rawValue: UInt32(index + 1)), at: position) {
                ($0.type, $0.altitude, $0.groundSpeed, $0.heading) = ("B738", .feet(3000), 240, 0)
            }
        }
        let area = CoverageArea(center: .sanFrancisco, radius: 25)
        return SkyScene(of: TrackSnapshot(of: reports), in: area, at: .zero).noiseForecast(above: level)
    }

    @Test("knows when an aircraft begins and ends to be audible")
    func findsNoises() throws {
        let noise = try #require(forecast(passingAfter: [120]).noises.first)
        // 45 dB(A) are reached at a distance of 2.8 miles, which is 42 seconds before the pass.
        #expect(abs(noise.period.lowerBound.seconds - 93) < 5)
        #expect(abs(noise.period.upperBound.seconds - 177) < 5)
        #expect((66...69).contains(noise.level))
        #expect(forecast(passingAfter: [120], above: 70).noises.isEmpty)
    }

    @Test("knows the next quiet period, and joins noises that follow each other")
    func findsQuietPeriods() throws {
        let forecast = forecast(passingAfter: [60, 130, 330])
        let now = try #require(forecast.quietPeriod(after: .zero))
        #expect(now.lowerBound == .zero)
        #expect(abs(now.upperBound.seconds - 33) < 5)
        #expect(forecast.isEndKnown(of: now))
        let next = try #require(forecast.quietPeriod(after: Timestamp(seconds: 50)))
        #expect(abs(next.lowerBound.seconds - 187) < 5)
        #expect(abs(next.upperBound.seconds - 303) < 5)
        #expect(
            forecast.quietPeriod(after: Timestamp(seconds: 320)) == nil,
            "Nobody knows what comes after six minutes."
        )
    }

    @Test("promises silence only for the time that can be predicted")
    func knowsItsEnd() throws {
        let forecast = forecast(passingAfter: [])
        let quiet = try #require(forecast.quietPeriod(after: Timestamp(seconds: 10)))
        #expect(quiet == Timestamp(seconds: 10)...Timestamp(seconds: SkyScene.validity))
        #expect(!forecast.isEndKnown(of: quiet))
    }
}
