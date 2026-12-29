import Foundation
import NearbyAircraftCore

// Connects the engine to the services of the device.

extension AppModel {
    // MARK: Location

    /// Where the app observes the sky.
    var observedLocation: UserLocation { settings.core.fixedLocation.map(UserLocation.known) ?? location }

    /// The traffic around the user, or why there is none.
    public enum Surroundings: Sendable {
        case loading
        case locationDenied
        /// No server responds.
        case noConnection
        /// - Parameter isUpToDate: `false` if no server responds any more.
        case scene(SkyScene, isUpToDate: Bool)
    }

    public var surroundings: Surroundings {
        let coverage = surroundingsCoverage.value
        // Without new data, a scene without aircraft only means that the old ones have been removed.
        if let scene = scene.value, !scene.flights.isEmpty || [.partial, .complete].contains(coverage) {
            return .scene(scene, isUpToDate: coverage != .failing)
        }
        if observedLocation == .denied { return .locationDenied }
        return coverage == .failing ? .noConnection : .loading
    }

    /// Whether distances and directions from the user can be wrong.
    public var isLocationApproximate: Bool {
        settings.core.fixedLocation == nil && location.coordinate != nil && services.isLocationApproximate
    }

    /// The user can withdraw the permission or give it again while the app is not open.
    func checkLocationPermission() {
        if services.isLocationDenied {
            location = .denied
        } else if location == .denied {
            location = .unknown
        }
    }

    func updateLocation() {
        // First the map. Otherwise, there could be another query for the surroundings of a user who no longer allows that.
        moveMapToUser()
        core.setLocation(location)
    }

    func moveMapToUser() {
        switch observedLocation {
        case .unknown: break
        case .known(let location): map.userDidMove(to: location)
        case .denied: map.showWorld()
        }
    }

    func observeLocation() async {
        updateLocation()
        // The device can need some seconds. Until then, the map shows the last known location.
        if let last = await core.lastKnownLocation(), observedLocation == .unknown { map.userDidMove(to: last) }
        await services.observeLocation { location in
            guard location != self.location else { return }
            self.location = location
            updateLocation()
        }
    }

    // MARK: Network

    func observeNetwork() async {
        var wasOnline = true
        await services.observeNetwork { state in
            core.setDataUsage(state.dataUsage)
            if state.isOnline, !wasOnline {
                await core.deviceDidConnect()
                await announceSpaceStation()
            }
            wasOnline = state.isOnline
        }
    }

    // MARK: Closest aircraft

    func updateClosestAircraft() async {
        repeat {
            let closest = core.scene.value?.closestAircraft(at: clock.now, previous: closestAircraft)
            if closest != closestAircraft { closestAircraft = closest }
        } while (try? await clock.sleep(for: 2)) != nil
    }

    /// The answer to the question what is flying over the user.
    public enum ClosestAircraftAnswer: Sendable {
        /// - Parameter isLocationCurrent: `false` if only the location of the last session is known.
        case aircraft(NearbyFlight?, isLocationCurrent: Bool)
        case locationDenied
        case locationUnknown
        case noConnection
    }

    /// Finds the closest aircraft, even while the app is not open.
    public func findClosestAircraft() async -> ClosestAircraftAnswer {
        let isLocationCurrent = await updateLocationOnce()
        do {
            // While the app is not open, the scene can be that of another place.
            let isUpToDate = isInForeground && core.scene.value.map { clock.now - $0.timestamp < 30 } ?? false
            if !isUpToDate { _ = try await core.refresh(for: .question, timeout: 15) }
        } catch LocationError.denied {
            return .locationDenied
        } catch LocationError.unknown {
            return .locationUnknown
        } catch {
            return .noConnection
        }
        return .aircraft(core.scene.value?.nearbyFlights(at: clock.now).first, isLocationCurrent: isLocationCurrent)
    }

    /// Returns whether the location is known now.
    private func updateLocationOnce() async -> Bool {
        // While the app is open, the location is always up to date.
        if settings.core.fixedLocation != nil || isInForeground && location != .unknown { return true }
        let location = await services.currentLocation(timeout: 4)
        guard location != .unknown else { return false }
        self.location = location
        updateLocation()
        return true
    }

    // MARK: Alerts

    /// Adds or replaces a rule. Returns `false` if the user does not allow notifications. Then alerts only appear in the list.
    public func setAlertRule(_ rule: AlertRule) async throws -> Bool {
        try await core.alerts.setRule(rule)
        return await services.requestNotificationPermission()
    }

    func postAlerts() async { for await alerts in core.alerts.alerts.values { await notify(of: alerts) } }

    /// Notifies the user of the alerts that are new since the last call, also if that was before the last launch.
    func notify(of alerts: [AircraftAlert]) async {
        // Dates would not be enough, because the clock of the device can have been wrong.
        let old = Set(services.value([AircraftAlert.ID].self, for: .notifiedAlerts) ?? [])
        let new = alerts.filter { !old.contains($0.id) }
        guard !new.isEmpty else { return }
        services.setValue(alerts.map(\.id), for: .notifiedAlerts)
        // After a break, many aircraft can match the same rule at once.
        for rule in core.alerts.rules.value {
            let alerts = new.filter { $0.ruleID == rule.id }
            if !alerts.isEmpty { await services.notify(of: alerts, units: settings.units) }
        }
    }

    // MARK: Space Station

    func announcesSpaceStationDidChange() async {
        // The device does not accept a notification before the user has answered the question for the permission.
        if settings.announcesSpaceStation, await !services.requestNotificationPermission() {
            isSpaceStationPermissionMissing = true
            settings.announcesSpaceStation = false
        }
        await announceSpaceStation()
    }

    /// Announces the next pass for every new place of the user.
    func keepSpaceStationAnnounced() async {
        var lastLocation: Coordinate?
        for await scene in core.scene.values {
            guard let location = scene?.area.center else { continue }
            if let lastLocation, lastLocation.distance(to: location) < 20 { continue }
            lastLocation = location
            await announceSpaceStation()
        }
    }

    /// Schedules a notification ten minutes before the next pass.
    func announceSpaceStation() async {
        guard settings.announcesSpaceStation else { return services.removeSpaceStationNotification() }
        // In the background, there may have been no reason to determine the location.
        var location = core.observedLocation
        if location == nil { location = await core.lastKnownLocation() }
        guard let location else { return }
        do {
            let pass = try await core.nextSpaceStationPass(over: location)
            // The user can have turned it off in the meantime.
            guard settings.announcesSpaceStation else { return }
            if let pass, pass.start.date - 600 > clock.date {
                await services.scheduleNotification(for: pass, at: pass.start.date - 600)
            } else {
                // There can still be one for the place where the user was before.
                services.removeSpaceStationNotification()
            }
        } catch {
            core.environment.logError("The next pass of the Space Station is unknown: \(error)")
        }
    }

    // MARK: Followed flight

    public func isFollowing(_ aircraft: AircraftAddress) -> Bool {
        guard let flight = followedFlight.value else { return false }
        return flight.track?.address == aircraft && !flight.status.isOver
    }

    func updateLiveActivities() async {
        for await _ in core.follower.flight.values { await updateLiveActivity() }
    }

    func updateLiveActivity() async {
        // Before it is known which flight the user follows, the activity of the last launch must not end.
        if await core.follower.load() { await showLiveActivity(for: core.follower.flight.value) }
    }

    private func endLiveActivities(except aircraft: AircraftAddress? = nil) async {
        for other in services.liveActivities where other != aircraft { await services.endLiveActivity(for: other, nil) }
    }

    /// Starts, updates or ends the Live Activity.
    private func showLiveActivity(for flight: FollowedFlight?) async {
        guard let flight else { return await endLiveActivities() }
        guard let aircraft = flight.track?.address, let content = FlightActivityContent(flight, clock: clock) else {
            // After a launch, it takes a moment to find the flight again. Its activity remains, but not that of another one.
            if flight.status.isOver || lastLiveActivity?.flightDate != flight.startDate { await endLiveActivities() }
            return
        }
        await endLiveActivities(except: aircraft)
        let isShown = services.liveActivities.contains(aircraft)
        if flight.status.isOver {
            if isShown { await services.endLiveActivity(for: aircraft, content) }
        } else if isShown {
            await services.updateLiveActivity(for: aircraft, content)
        } else {
            startLiveActivity(for: aircraft, content, flightDate: flight.startDate)
        }
    }

    /// Starts the Live Activity of a flight, unless the user has removed it.
    private func startLiveActivity(for aircraft: AircraftAddress, _ content: FlightActivityContent, flightDate: Date) {
        if let last = lastLiveActivity, last.flightDate == flightDate {
            if last.wasRemoved { return }
            // iOS ends every activity after eight hours. If it is missing earlier, the user has removed it. Before the departure,
            // another aircraft can take over the flight, and needs an activity of its own.
            if last.aircraft == aircraft, clock.date.timeIntervalSince(last.startDate) < 8 * 3600 - 60 {
                lastLiveActivity?.wasRemoved = true
                return
            }
        }
        if services.startLiveActivity(for: aircraft, content) {
            lastLiveActivity = LiveActivityRecord(flightDate: flightDate, aircraft: aircraft, startDate: clock.date)
        }
    }

    private var lastLiveActivity: LiveActivityRecord? {
        get { services.value(LiveActivityRecord.self, for: .lastLiveActivity) }
        set { services.setValue(newValue, for: .lastLiveActivity) }
    }
}

/// What the app remembers of the latest Live Activity.
private struct LiveActivityRecord: Codable {
    /// When the user began to follow the flight.
    let flightDate: Date
    let aircraft: AircraftAddress
    let startDate: Date
    var wasRemoved = false
}
