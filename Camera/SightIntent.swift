import AppIntents

/// Opens the sight with the camera. While the device is locked, iOS opens the capture extension instead.
struct SightIntent: CameraCaptureIntent {
    static let title: LocalizedStringResource = "Look Up"
    static let description = IntentDescription("Shows which aircraft are in front of the camera.")

    /// The extension does not need to know anything about the app.
    struct AppContext: Codable, Sendable {}

    @Dependency private var opener: SightOpener

    @MainActor
    func perform() async throws -> some IntentResult {
        opener.open()
        return .result()
    }
}

/// How the app opens the sight. The extensions only need to know that there is something of this kind.
@MainActor
final class SightOpener {
    let open: () -> Void

    init(_ open: @escaping () -> Void) { self.open = open }
}
