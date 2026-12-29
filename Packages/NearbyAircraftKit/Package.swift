// swift-tools-version: 6.0
import PackageDescription

// Apple platforms have their own module for SQLite.
let sqlite: Target.Dependency = .target(name: "CSQLite", condition: .when(platforms: [.linux]))

let package = Package(
    name: "NearbyAircraftKit",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [
        .library(name: "NearbyAircraftCore", targets: ["NearbyAircraftCore"]),
        .library(name: "NearbyAircraftPresentation", targets: ["NearbyAircraftPresentation"]),
    ],
    targets: [
        .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
        .target(name: "NearbyAircraftCore", dependencies: [sqlite], resources: [.copy("Atlas/Resources/world.sqlite")]),
        .target(name: "NearbyAircraftPresentation", dependencies: ["NearbyAircraftCore"]),
        .target(name: "NearbyAircraftTestKit", dependencies: ["NearbyAircraftCore"]),
        .testTarget(
            name: "NearbyAircraftCoreTests",
            dependencies: ["NearbyAircraftCore", "NearbyAircraftTestKit"],
            resources: [.copy("Resources")]
        ),
        .testTarget(
            name: "NearbyAircraftPresentationTests",
            dependencies: ["NearbyAircraftPresentation", "NearbyAircraftTestKit"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
