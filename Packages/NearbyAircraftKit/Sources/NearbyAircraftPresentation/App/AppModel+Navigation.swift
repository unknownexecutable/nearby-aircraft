import Foundation
import NearbyAircraftCore

extension AppModel {
    /// - Parameter aircraft: What the user is looking for, or `nil` for anything.
    public func openSight(for aircraft: AircraftAddress? = nil) {
        page = nil
        sight.target = aircraft
        isSightShown = true
    }

    /// Opens a ``DeepLink``. Other URLs are ignored.
    public func open(_ url: URL) {
        if let link = DeepLink(url) { open(link) }
    }

    /// - Parameter action: The button of a notification, or `nil` if the user has tapped something else.
    func open(_ link: DeepLink, for action: NotificationAction?) {
        guard case .aircraft(let aircraft) = link, let action else { return open(link) }
        switch action {
        case .lookUp: open(.sight(aircraft))
        case .follow:
            open(link)
            core.environment.startMainTask { await self.follow(aircraft) }
        }
    }

    public func open(_ link: DeepLink) {
        // Before that, there is nothing to see.
        guard hasFinishedWelcome else { return }
        guard !isVisitingFriend || !link.isAboutOwnSky else {
            problem = .visitingFriend
            return
        }
        switch link {
        case .radar:
            isMapShown = false
            show(.radar)
        case .nearby: show(.today)
        case .alerts: page = .alerts
        case .dayPicture: page = .dayPicture
        case .sounds: page = .sounds
        case .photos: page = .photos
        case .spaceStation: page = .spaceStation
        case .sight(let address): openSight(for: address)
        case .aircraft(let address): page = .aircraft(address)
        case .card(let type): page = .card(type)
        }
    }

    /// Shows a tab, with nothing in front of it.
    func show(_ tab: Tab) {
        (page, isSightShown) = (nil, false)
        self.tab = tab
    }

    public func open(_ result: SearchResult) {
        switch result {
        case .aircraft(let track): page = .aircraft(track.address)
        case .airport(let airport): page = .airport(airport)
        case .airline(let airline, _):
            map.searchFilter = MapModel.SearchFilter(airline)
            showMap()
        case .type(let type, _, _):
            map.searchFilter = MapModel.SearchFilter(type: type)
            showMap()
        case .city(let city):
            map.show(city.coordinate, isAnimated: false)
            showMap()
        }
    }

    func showMap() {
        isMapShown = true
        show(.radar)
    }

    /// Opens the page of the aircraft at a point on the scope.
    public func openAircraftOnScope(at point: CGPoint) {
        guard let address = scope.renderer.aircraft(at: point) else { return }
        if let flight = core.scene.value?.nearbyFlight(address, at: clock.now) { play(.note(for: flight.altitude)) }
        page = .aircraft(address)
    }

    /// The user turns the beam of the scope with a finger.
    public func turnBeam(from start: CGPoint, to point: CGPoint) {
        guard introduction == nil else { return }
        scope.turnBeam(from: start, to: point)
        if scope.turnCount > 0.3, !settings.hasTurnedBeam { settings.hasTurnedBeam = true }
    }

    /// Whether to tell the user that they can turn the beam. Before that, they should have seen an aircraft.
    public var showsBeamHint: Bool {
        !settings.hasTurnedBeam && introduction == nil && scope.isReady
            && collectionContents.value?.seenTypes.isEmpty == false
    }

    public func dismissBeamHint() { settings.hasTurnedBeam = true }

    /// Searches everywhere, as if the user had typed the text and submitted it.
    public func search(for text: String) async {
        show(.search)
        search.text = text
        await search.searchWorldwide()
    }

    public func showOnMap(_ airport: Atlas.Airport) {
        showMap()
        map.show(airport.coordinate, radius: 10, isAnimated: false)
    }

    public func showOnMap(_ event: SkyEvent) {
        showMap()
        map.show(event.place, radius: 15, isAnimated: false)
        // It may already be gone.
        if let address = event.aircraft.first?.address, !event.isOver { map.select(address) }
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

extension DeepLink {
    /// Whether it leads to something that is only known for the place where the user is.
    fileprivate var isAboutOwnSky: Bool {
        switch self {
        case .sight, .sounds, .dayPicture, .spaceStation: true
        case .radar, .nearby, .alerts, .photos, .aircraft, .card: false
        }
    }
}
