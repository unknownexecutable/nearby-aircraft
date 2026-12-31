// The simulator may not have it.
#if canImport(VisualIntelligence)
import AppIntents
import NearbyAircraftPresentation
import OSLog
import VisualIntelligence

/// Names the aircraft in view when the user aims visual intelligence at the sky, for example with the Camera Control.
struct VisualSearch: IntentValueQuery {
    @Dependency private var model: AppModel

    func values(for input: SemanticContentDescriptor) async throws -> [AircraftEntity] {
        Logger.app.debug("Visual intelligence recognizes \(input.labels.joined(separator: ", "), privacy: .public)")
        return await model.visibleEntities(labels: input.labels)
    }
}

extension AppModel {
    fileprivate func visibleEntities(labels: [String]) async -> [AircraftEntity] {
        await findVisibleAircraft(labels: labels).map { AircraftEntity($0, settings.units) }
    }
}
#endif
