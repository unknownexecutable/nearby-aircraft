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
        .library(name: "NearbyAircraftCapture", targets: ["NearbyAircraftCapture"]),
        .library(name: "NearbyAircraftDemo", targets: ["NearbyAircraftDemo"]),
    ],
    targets: [
        .systemLibrary(name: "CSQLite", providers: [.apt(["libsqlite3-dev"])]),
        // A target of its own, because the capture extension must not contain the atlas.
        .target(name: "NearbyAircraftCapture"),
        .target(
            name: "NearbyAircraftCore",
            dependencies: ["NearbyAircraftCapture", sqlite],
            resources: [.copy("Atlas/Resources/world.sqlite")]
        ),
        .target(name: "NearbyAircraftPresentation", dependencies: ["NearbyAircraftCapture", "NearbyAircraftCore"]),
        .target(name: "NearbyAircraftTestKit", dependencies: ["NearbyAircraftCore"]),
        .target(name: "NearbyAircraftDemo", dependencies: ["NearbyAircraftPresentation", "NearbyAircraftTestKit"]),
        .testTarget(
            name: "NearbyAircraftCoreTests",
            dependencies: ["NearbyAircraftCapture", "NearbyAircraftCore", "NearbyAircraftTestKit"],
            // Two folders, because Xcode cannot sign a bundle that contains one with the name Resources.
            resources: [.copy("Resources/Fixtures"), .copy("Resources/Reference")]
        ),
        .testTarget(
            name: "NearbyAircraftPresentationTests",
            dependencies: [
                "NearbyAircraftCapture", "NearbyAircraftPresentation", "NearbyAircraftTestKit", "NearbyAircraftDemo",
            ]
        ),
    ],
    swiftLanguageModes: [.v6]
)
