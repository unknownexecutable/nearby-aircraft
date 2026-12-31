import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("App settings")
struct AppSettingsTests {
    private func decode(_ json: String) throws -> AppSettings {
        try JSONDecoder().decode(AppSettings.self, from: Data(json.utf8))
    }

    @Test("are the same after they have been stored")
    func areStored() throws {
        var settings = AppSettings()
        settings.units = .metric
        settings.core.radius = 50
        settings.core.includesGroundTraffic = true
        settings.core.recordedHours = 6
        settings.core.fixedLocation = .sanFrancisco
        settings.mapFilter.groups = [.military]
        settings.keepsScreenOn = true
        settings.announcesSpaceStation = true
        settings.announcesNewTypes = true
        settings.announcesDay = true
        settings.showsSunCrossings = true
        settings.core.receiverAddress = "raspberrypi.local"
        #expect(try JSONDecoder().decode(AppSettings.self, from: JSONEncoder().encode(settings)) == settings)
    }

    @Test("keep all other values if one is missing or not supported")
    func surviveUpdates() throws {
        #expect(try decode("{}") == AppSettings())
        let settings = try decode(#"{"units":"leagues","radius":"far","recordedHours":6,"keepsScreenOn":true,"new":1}"#)
        #expect(settings.units == .aviation)
        #expect(settings.core.radius == 25)
        #expect(settings.core.recordedHours == 6)
        #expect(settings.keepsScreenOn)
    }
}
