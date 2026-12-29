# Architecture

```
App, Widgets                 views, renderer, services of iOS         SwiftUI, WidgetKit, ...
NearbyAircraftPresentation   models of the app, camera, frames        Foundation, Observation
NearbyAircraftCore           feeds, tracks, flight model, storage     Foundation, SQLite
```

Each layer knows only the ones below it. Everything that decides something belongs in the package, where it can be tested without a device. The code of the app draws and talks to iOS.

## From a server to the screen

```
adsb.lol, adsb.fi
      |
RequestGateway    limits, retries, cache
      |
FeedPool          the feeds as if they were one
      |
AreaPoller        a worker for each server, which decides what to load next
      |
TrackStore        merges the scans of all servers into one track per aircraft
      |
      +--> SkyScene     the surroundings of the user
      +--> MapPicture   the visible part of the map
              |
           MapFrame     every aircraft at the time of a frame
```

Scans arrive every few seconds, but the aircraft on the screen move all the time. A `SkyScene` or `MapPicture` therefore contains a `Trajectory` for each aircraft, and the renderer asks it for a position in every frame. The flight model behind it, `TrajectoryIntegrator`, knows turns, climbs and approaches. A new trajectory starts where the old one was on the screen and blends into the new course within some seconds, so nothing jumps. The model always begins at the last report, even if that is minutes old. An aircraft that nobody receives on the ground thus lands on the screen, too, and disappears there.

`AircraftCore` is the entrance to the engine. Its setters say what the user wants to see, and `AsyncCurrentValue` publishes what there is to see. An observer that is slow misses values in between, but never gets an old one.

## From the user to the engine

```
views            show the state of the models, and call their functions
  |
AppModel         settings, navigation, foreground and background
  +-- MapModel      camera, selection, PlaybackModel
  +-- SearchModel   results while the user is typing
  |
  +--> AircraftCore
  +--> DeviceServices   location, network, notifications, Live Activities, storage
```

`AppModel` owns the engine. It passes on where the user is and what they want, and tells iOS about alerts and the followed flight. Everything that it needs from iOS is a function of the protocol `DeviceServices`. `PhoneServices` in the app implements it.

A page that loads data for as long as it is open, such as that of an airport, reads an `AsyncStream` of the engine directly.

## Decisions

**One gateway for all requests.** The servers are free community projects, and the app must never exceed their limits, not even together with its widgets, which run in another process. `RequestGateway` therefore counts every request in a database that both processes share, before it is sent. A server that has problems or asks for a pause is left alone for a while.

**Every server has a worker of its own.** When its server accepts a request, a worker of `AreaPoller` loads the area whose data is the most outdated. The servers have different receivers, so they take turns with each area. A server that has lost its receivers sends empty lists. The other one only relies on them if it has found nothing either. A server that is slow or down only stops its own worker. That one waits longer after every failure, up to a minute, no matter how many areas the map has. If only one area fails, the others are updated as usual. adsb.lol accepts 500 requests per day, or one every three minutes. If it is the only server left, that is enough for the surroundings of the user and the center of the map. When the device is online again, `RequestGateway` forgets the failures and tells everything that waits for another attempt, so that all of it is loaded within seconds.

**The flight model comes from recorded flights.** The archive of adsb.lol contains the positions of every aircraft for each day. A copy of the engine received an hour of the traffic of December 26, 2026 around each of Los Angeles, Chicago, London and Salt Lake City, with a list every five seconds, and compared its predictions with where the aircraft really went. The time constants of turns, the speeds on an approach and the rules that choose a runway are the values with the smallest errors. These are the mean errors of 43,000 predictions, in nautical miles:

| After | 10 s | 30 s | 60 s | 120 s |
| --- | --- | --- | --- | --- |
| Straight line | 0.019 | 0.126 | 0.43 | 1.41 |
| Flight model | 0.011 | 0.085 | 0.32 | 1.16 |

After half a minute, four fifths of the remaining error come from the third of the aircraft that turn or are about to turn. The data does not say how long a turn will last.

**Structured concurrency.** While the app is open, a single task group runs the engine and everything that connects it to iOS. When the user leaves the app, its task is cancelled. It ends after the engine has stored its data and closed its databases. iOS terminates an app that is suspended with an open database in a shared folder, so a background task keeps the app awake until then. Outside of that time, a database is only open during an access.

**Views cannot bypass the models.** Most of the engine is declared as `package`. A view only sees what it displays and the few functions that stand for something the user does, such as following a flight.

**Time is a parameter.** The engine and the models take the clock and the executor from a `CoreEnvironment`. The tests replace them with a simulated clock and a single thread, on which an hour takes a fraction of a second and every run has the same order.

**Three databases.** `user.sqlite` contains what cannot be replaced: the spotter log, the alert rules and the followed flight. It is part of the backup of the device, and the engine keeps a copy in case the file is damaged. `cache.sqlite` and `recording.sqlite` can be deleted at any time.

**The atlas is a database, too.** Airports, airlines, aircraft types, cities and coasts are in a read-only SQLite file that `Tools/atlas` creates. A map reads only the lines that it shows. For the search, the file contains every name without accents and in other common spellings, so that `Zuerich`, `st louis` and `Copenhagen` lead to the right airports.

**Rounded locations.** Before a location becomes part of a request, `CoarseCoordinate` rounds it to two decimals, which is about half a mile. When the user withdraws the permission, the engine deletes the last location, all stored responses and the recorded traffic. The alerts and the spotter log remain. They contain aircraft, but no places. A place that the user has chosen to observe instead of their location is a setting and remains as well.

**SQLite without a wrapper library, and no other dependencies.** The engine needs a few dozen queries, so fewer than 400 lines of its own are easier to maintain than a dependency.

## Tests

- Every suite describes one type or feature. The names of the tests are sentences about it.
- `SimulatedPhone` runs the whole app without its views. It implements `DeviceServices`, and tests let it lose the network, withdraw the permission, open and leave the app, or terminate it. `Simulation` executes the main actor as well. Swift has no official way to do that, so it uses a hook of the runtime.
- `SimulatedNetwork` stands in for all servers. It can be slow, broken or offline, and it reports every request that breaks a limit.
- `ChaosTests` and `AppChaosTests` do all of this in random order for hours of simulated time, and check that the engine and the app recover. `CHAOS_SEEDS=100` runs more of them. A seed that fails always fails in the same way.
- `RecordedFlightTests` compare the predictions with what 1,150 aircraft really did, so that a change of the flight model does not make them worse unnoticed. Two complete lists of real traffic, from Los Angeles and London, are followed from the decoder to the predicted landings.
- The engine is a port of a widget in JavaScript. `Resources/Reference` contains thousands of its inputs and results. Where the engine is different on purpose, the test says why.
- `Benchmarks` measure the work for 5,000 aircraft, and for 20,000 on a map of a continent: `BENCHMARK=1 swift test -c release -Xswiftc -enable-testing --filter Benchmarks`.

## Adding something

- **A feature of the engine** that depends on the traffic is a function of a `SkyScene` or a `TrackSnapshot`, like `overheadPasses`. If it has to remember something, it is an actor with an `AsyncCurrentValue`, like `SpotterLog`.
- **Data for a page** that is only loaded while the page is open is an `AsyncStream`, like `flightDetails(of:)`. It ends when the page disappears.
- **A server** is a case of `FeedProvider` or a small service with a `RequestPolicy`, like `WeatherService`.
- **Something that iOS does for the app** is a function of `DeviceServices`. The compiler then asks for it in `PhoneServices` and in `SimulatedPhone`.
- **A setting** is a property of `AppSettings`. An older file without it keeps all other settings.

## Limits

- iOS runs the app in the background every 20 minutes at best. Alerts within seconds would need a server that sends push notifications.
- In the background, iOS does not report the location. Alerts then refer to the last known one.
- The Live Activity of a flight is updated while the app is open and when iOS runs it in the background. In between, it continues with the last prediction and turns pale after six minutes.
- The free feeds have no timetables, delays or photos.
- adsb.lol plans to require a key for its API. It is meant for people who share the data of a receiver. Without one, adsb.fi will be the only server.
- Many airlines use callsigns that differ from the flight number, such as `BAW4K`. The feeds only contain the callsign, so such a flight cannot be found by the number on the ticket.
- Every device asks the servers by itself, every few seconds while the app is open. The volunteers who run them can bear that for some hundred users. For many thousands, the app needs a server of its own that asks once for everybody, as another case of `FeedProvider`.
