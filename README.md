# Nearby Aircraft

An iPhone app that shows the aircraft around you and the air traffic anywhere in the world. Swift 6, SwiftUI, iOS 26. It has no third-party dependencies.

**Status:** The engine and the models of the app are complete, and the tests run them as a whole on a simulated phone. The views, the widgets and the code that talks to iOS were written without Xcode. They have only been checked against stand-ins for the iOS SDK, and have not been compiled with it or run on a device yet. The screens use standard components. The visual design is still to come.

## Getting started

1. Create `Config/Local.xcconfig` with the line `DEVELOPMENT_TEAM = <your team ID>`. It is ignored by Git.
2. Open `NearbyAircraft.xcodeproj` with Xcode 26 and run the scheme `NearbyAircraft`.

The bundle identifier and the app group follow from `APP_IDENTIFIER` in `Config/Base.xcconfig`. The project is generated from `project.yml`, so run `xcodegen` after changing that file or adding files to the app.

## Structure

| Path | Contents |
| --- | --- |
| `App` | The app: its screens, the renderer of the map, the services of iOS, App Intents |
| `Widgets` | The Home Screen widget, the Live Activity and the control |
| `Shared` | Code that is compiled into both of them |
| `Packages/NearbyAircraftKit` | `NearbyAircraftCore`, the engine, `NearbyAircraftPresentation`, the models of the app, and `NearbyAircraftTestKit`, the simulated clock, network and sky for their tests |
| `UITests` | Tests of the app in the simulator |
| `Tools/atlas` | Creates the database of airports, airlines, aircraft types, cities and coasts |

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the parts work together and why.

## Tests

The package needs no Apple frameworks. So far, its tests have only been run on Linux, where they take about three minutes.

```sh
swift test --package-path Packages/NearbyAircraftKit
xcodebuild test -scheme NearbyAircraft -destination 'platform=iOS Simulator,name=iPhone 17'
swift format lint --strict --recursive App Shared Widgets UITests Packages
```

Linux needs `libsqlite3-dev` and, because of a mistake in the libraries of Swift 6.1, the argument `-Xlinker --allow-shlib-undefined`.

GitHub runs all three for every push that changes more than a document. The workflow `TestFlight` is started by hand and uploads a build. It needs the secrets `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID` and `APPLE_TEAM_ID`.

## Data sources

| Source | Data | Terms |
| --- | --- | --- |
| [adsb.lol](https://adsb.lol) | Aircraft, routes | Open Database License, 500 requests per day |
| [adsb.fi](https://adsb.fi) | Aircraft | Personal, non-commercial use, one request per second |
| [OpenStreetMap](https://www.openstreetmap.org/copyright) | Roads, shores and towns around the user | Open Database License |
| [Aviation Weather Center](https://aviationweather.gov) | Weather at airports | Public domain |
| [CelesTrak](https://celestrak.org) | Orbit of the Space Station | Free of charge |

A commercial version has to do without adsb.fi, or needs its permission. The app credits all sources in its settings.
