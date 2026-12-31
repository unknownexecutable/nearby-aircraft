import AppIntents
import CoreTransferable
import SwiftUI

extension View {
    /// Tells Siri what is on the screen, so that the user can ask about it.
    func showsEntity<Entity: AppEntity>(_ type: Entity.Type, _ identifier: Entity.ID) -> some View {
        userActivity((Bundle.main.bundleIdentifier ?? "") + ".viewing") { activity in
            activity.appEntityIdentifier = EntityIdentifier(for: type, identifier: identifier)
        }
    }
}

// What Siri reads, or passes on if the user allows it.

extension AircraftEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        // The distance would tell others where the user is.
        ProxyRepresentation(exporting: { (aircraft: AircraftEntity) in "\(aircraft.type), \(aircraft.flight)" })
    }
}

extension CardEntity: Transferable {
    static var transferRepresentation: some TransferRepresentation {
        ProxyRepresentation(exporting: { (card: CardEntity) in card.name })
    }
}
