import AppIntents
import NearbyAircraftCore
import NearbyAircraftPresentation

// Questions that the user can ask Siri, or with the Action button. The answer appears without opening the app.

struct ClosestAircraftIntent: AppIntent {
    static let title: LocalizedStringResource = "What Is Flying over Me?"
    static let description = IntentDescription("Names the closest aircraft.")

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AircraftEntity?> & ProvidesDialog
        & ShowsSnippetIntent
    {
        let answer = await model.findClosestAircraft()
        let flight = answer.aircraft
        return .result(
            value: await model.entity(for: flight?.id),
            dialog: answer.dialog(
                flight.map(description) ?? .init(String(localized: "There is no aircraft near you."))
            ),
            snippetIntent: AircraftSnippet(of: flight?.id)
        )
    }

    @MainActor
    private func description(of flight: NearbyFlight) -> Description {
        let units = model.settings.units
        let distance = units.spokenText(distance: flight.distance)
        return Description(
            spoken: TrafficCall(for: flight, facing: nil).text(units),
            shown: String(
                localized: "\(flight.track.typeName), \(distance) to the \(flight.skyPosition.azimuth.directionName)."
            )
        )
    }
}

struct HeardAircraftIntent: AppIntent {
    static let title: LocalizedStringResource = "What Was That?"
    static let description = IntentDescription("Names the aircraft that you have just heard.")

    @Dependency private var model: AppModel

    @MainActor
    func perform() async throws -> some IntentResult & ReturnsValue<AircraftEntity?> & ProvidesDialog
        & ShowsSnippetIntent
    {
        let answer = await model.findHeardAircraft()
        let heard = answer.aircraft
        return .result(
            value: await model.entity(for: heard?.id),
            dialog: answer.dialog(
                heard.map(description) ?? .init(String(localized: "It was probably not an aircraft."))
            ),
            snippetIntent: AircraftSnippet(of: heard?.id)
        )
    }

    @MainActor
    private func description(of heard: HeardAircraft) -> Description {
        let call = TrafficCall(for: heard)
        let delay = Duration.seconds(heard.delay).formatted(.units(width: .wide))
        return Description(
            spoken: call.type == nil
                ? String(localized: "It was probably an aircraft of an unknown type. The sound took \(delay).")
                : String(localized: "Probably \(call.text(model.settings.units)) The sound took \(delay)."),
            shown: String(localized: "Probably \(heard.track.typeName). The sound took \(delay).")
        )
    }
}

/// What Siri says about an aircraft.
private struct Description {
    /// If nobody looks at the screen. It has to say everything.
    let spoken: String
    /// Next to the snippet.
    let shown: String

    init(spoken: String, shown: String) { (self.spoken, self.shown) = (spoken, shown) }

    init(_ text: String) { self.init(spoken: text, shown: text) }
}

extension SkyAnswer {
    fileprivate var aircraft: Aircraft? {
        if case .aircraft(let aircraft, _) = self { aircraft } else { nil }
    }

    /// - Parameter description: Of what was found, or that nothing was found.
    fileprivate func dialog(_ description: Description) -> IntentDialog {
        IntentDialog(full: "\(text(description.spoken))", supporting: "\(text(description.shown))")
    }

    private func text(_ description: String) -> String {
        switch self {
        case .aircraft(_, isLocationCurrent: true): description
        case .aircraft(_, isLocationCurrent: false):
            String(localized: "\(description) This is for your last known location.")
        case .locationDenied:
            String(localized: "The app needs your location for this. You can allow it in the Settings app.")
        case .locationUnknown: String(localized: "The app does not know where you are. Please open it once.")
        case .noConnection: String(localized: "The aircraft databases do not respond.")
        case .visitingFriend: String(localized: "The app shows the sky above your friend at the moment.")
        }
    }
}
