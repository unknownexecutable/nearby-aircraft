# Nearby Aircraft

An iPhone app that shows what flies around you, tells you when to look up, and keeps a card for every type that you have seen. Swift 6, SwiftUI, iOS 26. It has no third-party dependencies and no server of its own.

**Status:** The engine and the models of the app are complete, and the tests run them as a whole on a simulated phone. The views, the widgets and the code that talks to iOS were written without Xcode. They have only been checked against stand-ins for the iOS SDK, and have not been compiled with it or run on a device yet.

## What it does

| Part | Contents |
| --- | --- |
| Radar | The aircraft around the user on the scope of a radar, and the traffic anywhere in the world on a map, live or from the last 24 hours |
| Today | Three goals for the day, new types that are on their way, what is going on in the sky, such as formations and emergencies, and when aircraft pass, land or cross the sun and the moon |
| Collection | A card for every type, with a photo that the user has taken, and sets, airlines, countries, points and a streak |
| Friends | Groups of friends with the points of the week. Aircraft can be handed off to a friend who sees them next, and a call can share the scope |
| Look up | What is in front of the camera, with names, and photos that know which aircraft they show |
| Sound | Which aircraft the user has just heard, and when it will be quiet |
| Upper air | Wind, temperature and contrails between 24,000 and 40,000 feet, measured with the aircraft there |
| Alerts, followed flight | Notifications for aircraft of any kind. A Live Activity follows a flight, and notifications tell when it comes into view and when it has landed |

What the app does outside of its own screens, for example in the Dynamic Island or with the Camera Control, is listed in [ARCHITECTURE.md](ARCHITECTURE.md#what-ios-does-for-the-app).

## Getting started

1. Create `Config/Local.xcconfig` with the line `DEVELOPMENT_TEAM = <your team ID>`. It is ignored by Git.
2. Open `NearbyAircraft.xcodeproj` with Xcode 26 and run the scheme `NearbyAircraft`. The scheme `Demo` runs the same screens with simulated traffic, a collection and friends, which is easier for working on them. There, the link `nearbyaircraft://widgets` shows the widgets, the Live Activity and the card of Siri.

The app needs a paid developer account, because iCloud, push notifications and SharePlay are not available to others. The demo does without them. With automatic signing, Xcode registers what is missing. By hand, it is this in the developer portal:

| Identifier | Capabilities |
| --- | --- |
| `com.unknownexecutable.nearbyaircraft` | App Groups, iCloud with CloudKit and key-value storage, Push Notifications, Group Activities, Time Sensitive Notifications |
| `com.unknownexecutable.nearbyaircraft.widget` | App Groups |
| `com.unknownexecutable.nearbyaircraft.capture` | None |
| `group.com.unknownexecutable.nearbyaircraft` | The app group of the first two |
| `iCloud.com.unknownexecutable.nearbyaircraft` | The iCloud container of the first one |

They all follow from `APP_IDENTIFIER` in `Config/Base.xcconfig`.

Builds from TestFlight and the App Store use the production environment of iCloud, which does not create record types by itself. Before the first one, create the type `Entry` with the field `content` of the type Encrypted Bytes in the [CloudKit Console](https://icloud.developer.apple.com), and deploy the schema. Until then, only the friends are missing.

App Review will ask why the app accepts connections without encryption. It only does so for devices in the network of the user or in their VPN, because the software for receivers has no certificates.

The project is generated from `project.yml`, so run `xcodegen` (2.45.1 or later, which knows the format of the app icon) after changing that file or adding files to the app. The app icon is `App/AppIcon.icon`, which Icon Composer opens.

## Structure

| Path | Contents |
| --- | --- |
| `App` | The app: its screens, the renderer of the map, the services of iOS, App Intents |
| `Widgets` | The widgets of the Home Screen and the Lock Screen, the Live Activity and the controls |
| `Capture` | The camera on the Lock Screen |
| `Camera` | Code that is compiled into the app and `Capture` |
| `Shared` | Code that is compiled into the app and `Widgets` |
| `Packages/NearbyAircraftKit` | `NearbyAircraftCore`, the engine, `NearbyAircraftPresentation`, the models of the app, `NearbyAircraftCapture`, the pictures from the Lock Screen, `NearbyAircraftTestKit`, the simulated clock, network and sky for the tests, and `NearbyAircraftDemo`, the contents of the demo |
| `Demo` | A second app that shows the same screens with these contents |
| `UITests` | Tests in the simulator: `AppTests` of the app, and `PageTests` of the demo, which take pictures of the pages |
| `Tools/atlas` | Creates the database of airports, airlines, aircraft types, cities and coasts |
| `widget.js`, `widget.json`, `states.json`, `replies.json` | An earlier widget. Links point to these files, so they stay where they are |

[ARCHITECTURE.md](ARCHITECTURE.md) explains how the parts work together and why.

## Tests

The package needs no Apple frameworks. So far, its tests have only been run on Linux, where they take about five minutes, and on Windows.

```sh
swift test --package-path Packages/NearbyAircraftKit
xcodebuild test -scheme NearbyAircraft -destination 'platform=iOS Simulator,name=iPhone 17'
swift format lint --strict --recursive App Camera Capture Demo Shared Widgets UITests Packages
```

Linux needs `libsqlite3-dev` and, because of a mistake in the libraries of Swift 6.1, the argument `-Xlinker --allow-shlib-undefined`.

GitHub runs these workflows:

| Workflow | When | What |
| --- | --- | --- |
| `Checks`, part `package` | Every push that changes more than a document, every pull request, or by hand | Checks the format and tests the package |
| `Checks`, part `compile` | Every pull request, or by hand | Compiles all targets for devices, and lists every error and warning |
| `Checks`, part `app` | After `compile` | Tests the app in the simulator and takes pictures of the pages. With the name of a test, such as `UITests/AppTests` or `PageTests/PageTests/testToday`, it starts at once and only runs that |
| `TestFlight` | By hand | Uploads a build. It needs the secrets `ASC_KEY_P8`, `ASC_KEY_ID`, `ASC_ISSUER_ID` and `APPLE_TEAM_ID` |

`codemagic.yaml` uploads a build from [Codemagic](https://codemagic.io), whenever a tag such as `testflight-1` is pushed. There, the app needs an API key of App Store Connect with the name `Nearby Aircraft`, a certificate for distribution, and an App Store profile each for the app, `.widget` and `.capture`.

In a private repository, a minute on a Mac counts as ten. GitHub only offers to start a workflow by hand if it is on the default branch, too.

Without a Mac, the artifacts of `Checks` show how a page looks. `screenshots` contains the pictures. `demo` contains `Demo.zip`, the demo for the simulator. A service that runs simulators with iOS 26 in the browser should accept that file, but nobody has tried it yet.

The simulator has no camera, compass, Camera Control or Action button, and does not wake the app up in the background as a device does. Before a release, try these on an iPhone, and also a receiver whose address is a number. Measure with the Power Profiler of Instruments how much energy the scope needs.

## Data sources

| Source | Data | Terms |
| --- | --- | --- |
| [adsb.lol](https://adsb.lol) | Aircraft, routes | Open Database License, 500 requests per day |
| [adsb.fi](https://adsb.fi) | Aircraft | Personal, non-commercial use, one request per second |
| The user's own receiver | Aircraft | Any software with a list like that of readsb or PiAware |
| [OpenStreetMap](https://www.openstreetmap.org/copyright) | Roads, shores and towns around the user | Open Database License |
| [Aviation Weather Center](https://aviationweather.gov) | Weather at airports | Public domain |

A commercial version has to do without adsb.fi, or needs its permission. The app credits all sources in its settings.
