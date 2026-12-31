import Foundation
import NearbyAircraftCore

extension AppModel {
    public func isFollowing(_ aircraft: AircraftAddress) -> Bool {
        guard let flight = followedFlight.value else { return false }
        return flight.track?.address == aircraft && !flight.status.isOver
    }

    /// Follows an aircraft, also while the app is not open.
    public func follow(_ aircraft: AircraftAddress) async {
        do {
            try await core.follow(aircraft)
        } catch {
            flightWasNotStored(error)
        }
        if !isInForeground { await core.follower.refresh() }
        await selectionDidChange()
    }

    /// Follows a flight, also while the app is not open.
    ///
    /// - Parameter text: A flight number, a callsign or a registration in any common notation.
    /// - Returns: What the servers know about the flight, or `nil` if the text cannot be any of these.
    public func followFlight(_ text: String) async -> FollowedFlight? {
        do {
            guard try await core.follower.follow(text) else { return nil }
        } catch {
            flightWasNotStored(error)
        }
        await core.follower.refresh()
        await selectionDidChange()
        return core.follower.flight.value
    }

    public func stopFollowing() async {
        do {
            try await core.follower.stop()
        } catch {
            flightWasNotStored(error)
        }
        await selectionDidChange()
    }

    private func flightWasNotStored(_ error: any Error) {
        core.environment.logError("The followed flight cannot be stored: \(error)")
        changeWasNotStored()
    }

    private func selectionDidChange() async {
        if isInForeground {
            guard core.follower.flight.value != nil, await services.requestNotificationPermission() else { return }
            // The device has not accepted a reminder before the user has answered.
            reminder = nil
            await showFollowedFlight()
        } else {
            await showFollowedFlight()
            if await needsBackgroundRefresh() { services.scheduleBackgroundRefresh() }
        }
    }

    func keepFollowedFlightShown() async {
        for await _ in core.follower.flight.values { await showFollowedFlight() }
    }

    /// With Siri, the user can follow a flight without opening the app, which cannot ask for the permission then.
    func allowReminders() async {
        guard await core.follower.load(), core.follower.flight.value?.status.isOver == false else { return }
        await selectionDidChange()
    }

    /// Shows what is known about the flight outside of the app.
    func showFollowedFlight() async {
        // Before it is known which flight the user follows, the activity of the last launch must not end.
        guard await core.follower.load() else { return }
        followedFlightUpdateCount += 1
        let updateCount = followedFlightUpdateCount
        let flight = core.follower.flight.value
        var view: UpcomingView?
        if let flight, let track = flight.track, !flight.status.isOver { view = await core.upcomingView(of: track) }
        // In the meantime, the user can have chosen another flight or another place.
        guard updateCount == followedFlightUpdateCount else { return }
        // If it is in view already, there is nothing to wait for.
        if let time = view?.time, time <= clock.now { view = nil }
        await showLiveActivity(for: flight, view)
        await scheduleReminder(for: view, of: flight?.name ?? "")
        if let flight, flight.status.isOver, announcedLanding != flight.startDate {
            announcedLanding = flight.startDate
            await services.notify(ofLandingOf: flight)
        }
    }

    /// Reminds the user to look up one minute before the aircraft comes into view.
    private func scheduleReminder(for view: UpcomingView?, of flight: String) async {
        if view == nil || reminder?.flight != flight {
            // The last one belongs to another flight or to an earlier launch.
            services.removeNotification(of: .followedFlight)
            reminder = nil
        }
        guard let view else { return }
        let date = clock.date(of: view.time) - 60
        // If it comes into view within a minute, there is no time for a reminder.
        guard date > clock.date else { return }
        // The prediction changes a little with every report, and a few seconds are not worth a new one.
        guard abs(reminder?.date.timeIntervalSince(date) ?? .infinity) > 15 else { return }
        reminder = (flight, date)
        await services.scheduleNotification(for: view, of: flight, at: date)
    }

    private func endLiveActivities(except aircraft: AircraftAddress? = nil) async {
        for other in services.liveActivities where other != aircraft { await services.endLiveActivity(for: other, nil) }
    }

    /// Starts, updates or ends the Live Activity.
    private func showLiveActivity(for flight: FollowedFlight?, _ view: UpcomingView?) async {
        guard let flight else { return await endLiveActivities() }
        guard let aircraft = flight.track?.address, let content = FlightActivityContent(flight, view, clock) else {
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
