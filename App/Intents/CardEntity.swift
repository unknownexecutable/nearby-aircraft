import AppIntents
import CoreSpotlight
import NearbyAircraftCore
import NearbyAircraftPresentation
import OSLog

/// The card of an aircraft type, as Spotlight, Siri and Shortcuts know it.
struct CardEntity: IndexedEntity {
    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Aircraft type"
    static let defaultQuery = CardQuery()

    /// The code of the type, such as `B744`.
    let id: String
    @Property(title: "Name") var name: String
    @Property(title: "Seen") var isSeen: Bool

    private let details: String
    private let face: CardFace?

    /// - Parameter hasPicture: Drawing hundreds of cards takes seconds.
    init(_ card: CollectionOverview.Entry, hasPicture: Bool = true) {
        id = card.type.code.string
        face = hasPicture ? CardFace(thumbnailOf: card.type, card.state) : nil
        details = "\(card.type.code), \(String(localized: card.state.name))"
        name = card.type.name
        isSeen = card.state == .seen
    }

    var displayRepresentation: DisplayRepresentation {
        DisplayRepresentation(
            title: "\(name)",
            subtitle: "\(details)",
            image: face.flatMap(DisplayRepresentation.Image.init)
        )
    }

    var attributeSet: CSSearchableItemAttributeSet {
        let attributes = defaultAttributeSet
        attributes.keywords = [id]
        return attributes
    }
}

struct CardQuery: EntityStringQuery {
    @Dependency private var model: AppModel

    @MainActor
    func entities(for identifiers: [CardEntity.ID]) async throws -> [CardEntity] {
        await model.cards(of: identifiers.map { ShortCode($0) }).map { CardEntity($0) }
    }

    /// The choices in the Shortcuts app.
    @MainActor
    func suggestedEntities() async throws -> [CardEntity] {
        await model.collectedCards().prefix(50).map { CardEntity($0) }
    }

    @MainActor
    func entities(matching text: String) async throws -> [CardEntity] {
        await model.cards(matching: text).map { CardEntity($0) }
    }
}

struct OpenCardIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open a Card"

    @Parameter(title: "Type") var target: CardEntity
    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult {
        model.open(.card(ShortCode(target.id)))
        return .result()
    }
}

extension PhoneServices {
    func indexCards(_ cards: [CollectionOverview.Entry]) async {
        do {
            let entities = cards.map { CardEntity($0, hasPicture: false) }
            try await CSSearchableIndex.default().indexAppEntities(entities)
        } catch {
            Logger.app.notice("The cards cannot be found: \(String(describing: error), privacy: .public)")
        }
    }
}
