import Foundation
import NearbyAircraftCore

// Connects the engine to the services of the device.

extension AppModel {
    // MARK: Location

    /// Where the app observes the sky.
    var observedLocation: UserLocation {
        (visitedArea?.center ?? settings.core.fixedLocation).map(UserLocation.known) ?? location
    }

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
        var coverage = surroundingsCoverage.value
        // The receiver of the user finds many aircraft, but not all, and it can be far away from the place that the app observes.
        if coverage != .complete, case .receiving = receiverStatus.value,
            let flights = scene.value?.flights, flights.contains(where: { $0.track.isReceivedByUser(at: clock.now) })
        {
            coverage = .partial
        }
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
        // iOS asks for the permission at once, and its question would cover the tube while it opens.
        if introduction == .firstTurn {
            guard (try? await clock.sleep(for: TubeWarmth.openingDuration + 0.5)) != nil else { return }
        }
        await services.observeLocation { location in
            guard location != self.location else { return }
            self.location = location
            updateLocation()
        }
    }

    // MARK: Network and energy

    func observeNetwork() async {
        var previous: NetworkState?
        await services.observeNetwork { state in
            dataUsage = state.dataUsage
            updateDataUsage()
            // Also at home, where the Wi-Fi replaces the cellular network.
            if let previous, state != previous, state.isOnline {
                friends.startSynchronization()
                await core.deviceDidConnect()
                await announceSpaceStation()
            }
            previous = state
        }
    }

    func observeEnergySaving() async {
        await services.observeEnergySaving { savesEnergy in
            // Aircraft move slowly on the screen, so half of the frames are enough.
            minimumFrameInterval = savesEnergy ? 1 / 30 : nil
            map.minimumFrameInterval = minimumFrameInterval
            updateDataUsage()
        }
    }

    /// Every query keeps the radio of the device on for some seconds.
    private func updateDataUsage() {
        let savesEnergy = minimumFrameInterval != nil
        core.setDataUsage(savesEnergy && dataUsage == .unrestricted ? .reduced : dataUsage)
    }

    // MARK: Closest aircraft

    /// Decides which aircraft are highlighted and marked.
    func updateHighlights() async {
        repeat {
            let scene = core.scene.value
            let closest = scene?.closestAircraft(at: clock.now, previous: closestAircraft)
            if closest != closestAircraft { closestAircraft = closest }
            let filter = core.awaitedAircraft
            let tracks = core.ownScene?.flights.map(\.track).filter { filter.contains($0, ofTypesAtLeast: .rare) } ?? []
            let awaited = Set(tracks.map(\.address) + friends.incomingHandoffs.map(\.handoff.aircraft))
            if awaited != awaitedAircraft { awaitedAircraft = awaited }
        } while (try? await clock.sleep(for: 2)) != nil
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
}
