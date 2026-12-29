import NearbyAircraftCore
import Observation

/// Finds flights, aircraft, airlines, airports and cities while the user types.
@MainActor @Observable
public final class SearchModel {
    /// The search on the servers, which starts when the user submits the text.
    public enum WorldwideSearch: Sendable {
        case idle
        case running
        case finished([Track])
        case failed
    }

    public var text = "" { didSet { if text != oldValue { textDidChange() } } }
    public var results: [SearchResult] {
        guard case .finished(let tracks) = worldwideSearch else { return localResults }
        // An aircraft of the surroundings can be among those that the servers have found.
        return localResults.filter { result in
            guard case .aircraft(let track) = result else { return true }
            return !tracks.contains { $0.address == track.address }
        }
    }
    /// What the app has found itself.
    private var localResults: [SearchResult] = []
    public private(set) var worldwideSearch = WorldwideSearch.idle
    /// Whether the search has finished and found nothing.
    public var hasNoResults: Bool {
        guard localResults.isEmpty, !text.isEmpty else { return false }
        return switch worldwideSearch {
        case .idle: text == searchedText
        case .finished(let tracks): tracks.isEmpty
        case .running, .failed: false
        }
    }

    /// The text to which the results belong.
    private var searchedText = ""
    @ObservationIgnored private let core: AircraftCore
    @ObservationIgnored private var task: Task<Void, Never>?

    init(core: AircraftCore) { self.core = core }

    private func textDidChange() {
        worldwideSearch = .idle
        task?.cancel()
        task = core.environment.startMainTask { [core, text] in
            // While the user is typing, a search would be outdated before it has finished.
            guard (try? await core.environment.clock.sleep(for: 0.1)) != nil else { return }
            let results = await Self.search(text, in: core)
            if !Task.isCancelled { (self.localResults, self.searchedText) = (results, text) }
        }
    }

    /// Does not run on the main actor, because it takes some milliseconds.
    private nonisolated static func search(_ text: String, in core: AircraftCore) async -> [SearchResult] {
        core.search(text)
    }

    /// Asks the servers for a flight or an aircraft anywhere in the world.
    public func searchWorldwide() async {
        let text = text
        worldwideSearch = .running
        let result: WorldwideSearch
        do {
            result = .finished(try await core.searchWorldwide(text))
        } catch FeedError.unsupportedQuery {
            // The text is a name, for which only the app has results.
            result = .idle
        } catch {
            result = .failed
        }
        if text == self.text { worldwideSearch = result }
    }
}
