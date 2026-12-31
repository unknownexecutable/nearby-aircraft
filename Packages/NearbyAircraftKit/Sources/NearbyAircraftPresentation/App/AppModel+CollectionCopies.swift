import Foundation
import NearbyAircraftCore

// Every installation of the app keeps a copy of its collection in the user's iCloud, and adds what the other ones have. The
// collection thus returns when the user has deleted the app or has a new iPhone.

/// What an installation of the app stores in iCloud.
struct StoredCollectionCopy: Codable {
    /// Different whenever the collection is.
    var version = UUID()
    let collection: CollectionCopy
}

extension AppModel {
    private struct State: Codable {
        /// The name of the own copy.
        var name = UUID().uuidString
        /// The versions of all copies, including the own one, that are part of the collection.
        var versions: [String: UUID] = [:]
        /// Whether it has never found the copy of another installation.
        var isAlone: Bool { versions.keys.allSatisfy { $0 == name } }
    }

    private var copyState: State {
        if let state = services.value(State.self, for: .collectionCopies) { return state }
        let state = State()
        services.setValue(state, for: .collectionCopies)
        return state
    }

    private func changeCopyState(_ change: (inout State) -> Void) {
        var state = copyState
        change(&state)
        services.setValue(state, for: .collectionCopies)
    }

    func keepCollectionsJoined() async {
        await services.observeCollectionCopies {
            do {
                try await joinCollections()
            } catch {
                core.environment.logError("The collection and its copies cannot be joined: \(error)")
            }
        }
    }

    private func joinCollections() async throws {
        let wasAlone = copyState.isAlone
        for (name, data) in services.collectionCopies {
            // A newer version of the app may use a format that this one does not know.
            guard let copy = try? JSONDecoder().decode(StoredCollectionCopy.self, from: data),
                copyState.versions[name] != copy.version
            else { continue }
            try await core.merge(copy.collection)
            changeCopyState { state in
                state.versions[name] = copy.version
                // Two iPhones have the same name after one of them was set up with the backup of the other.
                if name == state.name { state.name = UUID().uuidString }
            }
        }
        try await storeCollectionCopy()
        // The others are part of the own copy now. Without this, every installation would leave one behind. If another iPhone still
        // needs its copy, it stores it again.
        guard wasAlone else { return }
        let state = copyState
        for name in state.versions.keys where name != state.name { services.setCollectionCopy(nil, named: name) }
    }

    func storeCollectionCopy() async throws {
        let collection = try await core.collectionCopy()
        let name = copyState.name
        let stored = services.collectionCopies[name].flatMap {
            try? JSONDecoder().decode(StoredCollectionCopy.self, from: $0)
        }
        guard stored?.collection != collection else { return }
        let copy = StoredCollectionCopy(collection: collection)
        let data = try JSONEncoder().encode(copy)
        changeCopyState { $0.versions[name] = copy.version }
        services.setCollectionCopy(data, named: name)
    }
}
