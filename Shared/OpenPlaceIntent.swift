import AppIntents
import NearbyAircraftPresentation

/// What the user can open from Control Center, the Lock Screen, the Action button and Shortcuts. The sight has an intent of its
/// own, because it needs the camera.
enum AppPlace: String, AppEnum {
    case radar
    case sounds

    static let typeDisplayRepresentation: TypeDisplayRepresentation = "Place in the app"
    static let caseDisplayRepresentations: [AppPlace: DisplayRepresentation] = [
        .radar: "Radar", .sounds: "What was that?",
    ]

    var link: DeepLink {
        switch self {
        case .radar: .radar
        case .sounds: .sounds
        }
    }
}

struct OpenPlaceIntent: OpenIntent {
    static let title: LocalizedStringResource = "Open Nearby Aircraft"

    @Parameter(title: "Place") var target: AppPlace
    /// Only the app has it. iOS never runs the intent in the widget extension.
    @Dependency private var model: AppModel

    init() {}

    init(_ target: AppPlace) { self.target = target }

    @MainActor
    func perform() async throws -> some IntentResult {
        model.open(target.link)
        return .result()
    }
}
