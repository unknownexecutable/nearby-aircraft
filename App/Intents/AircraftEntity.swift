import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation
import UIKit

/// An aircraft around the user, as Siri and Shortcuts know it.
struct AircraftEntity: AppEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Aircraft"
    static let defaultQuery = AircraftQuery()

    /// The address of the transponder.
    let id: String
    @Property(title: "Flight") var flight: String
    @Property(title: "Type") var type: String
    @Property(title: "Distance") var distance: Measurement<UnitLength>
    /// `nil` if it is unknown.
    @Property(title: "Altitude") var altitude: Measurement<UnitLength>?

    private let details: String
    /// `nil` if the type is unknown.
    private let card: CardFace?

    init(_ summary: AircraftSummary, _ units: UnitSystem) {
        let flight = summary.flight
        let distance = units.text(distance: flight.distance)
        id = flight.id.description
        details = "\(flight.track.name), \(distance) \(flight.skyPosition.azimuth.compassText)"
        card = summary.type.map { CardFace(thumbnailOf: $0, summary.isSeen ? .seen : .onRadar) }
        self.flight = flight.track.name
        type = flight.track.typeName
        self.distance = units.distance(flight.distance)
        altitude = flight.altitude.feet.map(units.length)
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(type)",
            subtitle: "\(details)",
            image: card.flatMap(DisplayRepresentation.Image.init)
        )
    }
}

extension DisplayRepresentation.Image {
    /// A small picture of a card.
    init?(_ card: CardFace) {
        guard let data = card.picture(scale: 2).pngData() else { return nil }
        self.init(data: data)
    }
}

struct AircraftQuery: EntityQuery {
    @Dependency private var model: AppModel

    @MainActor
    func entities(for identifiers: [AircraftEntity.ID]) async throws -> [AircraftEntity] {
        var entities: [AircraftEntity] = []
        for identifier in identifiers {
            if let entity = await model.entity(for: AircraftAddress(identifier)) { entities.append(entity) }
        }
        return entities
    }

    /// The choices in the Shortcuts app.
    @MainActor
    func suggestedEntities() async throws -> [AircraftEntity] {
        _ = await model.findClosestAircraft()
        return await model.nearbySummaries().map { AircraftEntity($0, model.settings.units) }
    }
}

extension AppModel {
    func entity(for aircraft: AircraftAddress?) async -> AircraftEntity? {
        guard let aircraft, let summary = await summary(of: aircraft) else { return nil }
        return AircraftEntity(summary, settings.units)
    }
}

struct OpenAircraftIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open an Aircraft"

    @Parameter(title: "Aircraft") var target: AircraftEntity
    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        if let address = AircraftAddress(target.id) { model.open(.aircraft(address)) }
        return .result()
    }
}
