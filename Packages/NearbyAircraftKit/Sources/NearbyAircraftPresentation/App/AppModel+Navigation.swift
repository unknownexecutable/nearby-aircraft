import Foundation
import NearbyAircraftCore

extension AppModel {
    /// Opens a ``DeepLink``. Other URLs are ignored.
    public func open(_ url: URL) {
        guard let link = DeepLink(url) else { return }
        page = nil
        switch link {
        case .nearby: tab = .nearby
        case .alerts: tab = .alerts
        case .aircraft(let address): page = .aircraft(address)
        }
    }

    public func open(_ result: SearchResult) {
        switch result {
        case .aircraft(let track): page = .aircraft(track.address)
        case .airport(let airport): page = .airport(airport)
        case .airline(let airline, _):
            map.searchFilter = MapModel.SearchFilter(airline)
            tab = .map
        case .type(let type, _, _):
            map.searchFilter = MapModel.SearchFilter(type: type)
            tab = .map
        case .city(let city):
            map.show(city.coordinate, isAnimated: false)
            tab = .map
        }
    }

    /// Searches everywhere, as if the user had typed the text and submitted it.
    public func search(for text: String) async {
        page = nil
        tab = .search
        search.text = text
        await search.searchWorldwide()
    }

    public func showOnMap(_ airport: Atlas.Airport) {
        page = nil
        tab = .map
        map.show(airport.coordinate, radius: 10, isAnimated: false)
    }

    /// Returns `false` if the user does not allow the location.
    public func showUserOnMap(isAnimated: Bool) -> Bool {
        // If the device needs too long, the engine uses the last known location.
        if let location = observedLocation.coordinate ?? core.observedLocation {
            map.showUser(at: location, isAnimated: isAnimated)
        } else {
            map.showUserWhenLocated()
        }
        return observedLocation != .denied
    }
}
