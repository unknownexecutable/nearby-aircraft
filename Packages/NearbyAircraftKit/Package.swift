// swift-tools-version: 6.0
import PackageDescription

// Apple platforms have their own module for SQLite.
let sqlite: Target.Dependency = .target(name: "CSQLite", condition: .when(platforms: [.linux]))

let package = Package(
    name: "NearbyAircraftKit",
    platforms: [.iOS("26.0"), .macOS("26.0")],
    products: [.library(name: "NearbyAircraftCore", targets: ["NearbyAircraftCore"])],
    targets: [
        .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
        .target(name: "NearbyAircraftCore", dependencies: [sqlite], resources: [.copy("Atlas/Resources/world.sqlite")]),
        .target(name: "NearbyAircraftTestKit", dependencies: ["NearbyAircraftCore"]),
        .testTarget(
            name: "NearbyAircraftCoreTests",
            dependencies: ["NearbyAircraftCore", "NearbyAircraftTestKit"],
            resources: [.copy("Resources")]
        ),
    ],
    swiftLanguageModes: [.v6]
)
