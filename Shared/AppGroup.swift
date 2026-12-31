import Foundation
import NearbyAircraftCore
import NearbyAircraftPresentation
import OSLog

extension Logger {
    static let app = Logger(subsystem: Bundle.main.bundleIdentifier ?? "NearbyAircraft", category: "app")
}

/// The storage that the app and its widget extension share.
enum AppGroup {
    /// From `APP_GROUP` in `Config/Base.xcconfig`.
    private static let identifier = Bundle.main.object(forInfoDictionaryKey: "AppGroup") as? String ?? ""

    static let folder: URL = {
        if let folder = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: identifier) {
            return folder
        }
        Logger.app.fault(
            "The app group \(identifier, privacy: .public) is not in the entitlements. The widgets cannot see the app's data."
        )
        return .applicationSupportDirectory
    }()

    static let values = ValueStorage(
        in: folder.appending(path: "Library/Application Support/Values", directoryHint: .isDirectory)
    )
}

extension AppSettings {
    /// The settings that the app has stored.
    static var stored: AppSettings {
        AppSettings(stored: try? AppGroup.values.data(for: .settings)) { Logger.app.error("\($0, privacy: .public)") }
    }
}

extension AircraftCore {
    /// Creates the engine of this process.
    static func make(with settings: AppSettings) -> AircraftCore {
        let folder = AppGroup.folder.appending(path: "Library/Application Support", directoryHint: .isDirectory)
        let cacheFolder = AppGroup.folder.appending(path: "Library/Caches", directoryHint: .isDirectory)
        for folder in [folder, cacheFolder] {
            do {
                try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            } catch {
                Logger.app.fault("A folder cannot be created: \(String(describing: error), privacy: .public)")
            }
        }
        let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String ?? ""
        return AircraftCore(
            folder: folder,
            cacheFolder: cacheFolder,
            transport: URLSessionTransport(userAgent: "NearbyAircraft/\(version) (iOS)"),
            settings: settings.core,
            environment: CoreEnvironment { Logger.app.error("\($0, privacy: .public)") }
        )
    }
}
