# Architecture

```
App, Widgets, Capture        views, services of iOS                   SwiftUI, WidgetKit, ...
NearbyAircraftPresentation   models of the app, drawings, frames      Foundation, Observation
NearbyAircraftCore           feeds, tracks, flight model, storage     Foundation, SQLite
NearbyAircraftCapture        pictures from the Lock Screen            Foundation
```

Each layer knows only the ones below it. Everything that decides something belongs in the package, where it can be tested without a device. The code of the app draws and talks to iOS.

## From a server to the screen

```
adsb.lol, adsb.fi                            the user's own receiver
      |                                                |
RequestGateway    limits, retries, cache               |
      |                                                |
FeedPool          the feeds as if they were one        |
      |                                                |
AreaPoller        a worker for each server       ReceiverPoller
      |                                                |
      +------------------------+-----------------------+
                               |
TrackStore        merges all scans into one track per aircraft
      |
      +--> SkyScene     the surroundings of the user
      +--> MapPicture   the visible part of the map
```

Scans arrive every few seconds, but the aircraft on the screen move all the time. A `SkyScene` or `MapPicture` therefore contains a `Trajectory` for each aircraft, and `MapFrame`, `ScopeFrame` and `SightFrame` ask it for a position in every frame. The flight model behind it, `TrajectoryIntegrator`, knows turns, climbs and approaches. A new trajectory starts where the old one was on the screen and blends into the new course within some seconds, so nothing jumps. The model always begins at the last report, even if that is minutes old. An aircraft that nobody receives on the ground thus lands on the screen, too, and disappears there.

`AircraftCore` is the entrance to the engine. Its setters say what the user wants to see, and `AsyncCurrentValue` publishes what there is to see. An observer that is slow misses values in between, but never gets an old one.

## From the user to the engine

```
views            show the state of the models, and call their functions
  |
AppModel         settings, navigation, foreground and background
  +-- ScopeModel     range, brightness, selection
  +-- MapModel       camera, selection, PlaybackModel
  +-- SightModel     what the user aims at, with or without the camera
  +-- PhotosModel    photos of the sky, and what is on them
  +-- FriendsModel   groups, handoffs, membership
  +-- SearchModel    results while the user is typing
  |
  +--> AircraftCore
  +--> DeviceServices   location, motion, camera, notifications, Live Activities, iCloud, storage
```

`AppModel` owns the engine. It passes on where the user is and what they want, and tells iOS about alerts and the followed flight. Everything that it needs from iOS is a function of the protocol `DeviceServices`. `PhoneServices` in the app implements it.

Widgets, notifications, controls and Siri open places in the app with a `DeepLink`. While the app is not open, Siri, the Action button and the buttons of a Live Activity call functions of `AppModel` that load what they need by themselves, like `findClosestAircraft()`.

A page that loads data for as long as it is open, such as that of an airport, reads an `AsyncStream` of the engine directly.

## Where a feature is

| Feature | Engine | Models and drawings |
| --- | --- | --- |
| First launch | `SkyScene`, `Lookout` | `AppModel+Introduction`, `TubeWarmth` |
| Scope | `SkyScene` | `ScopeModel`, `ScopeRenderer`, `ScopeBeam` |
| Map, playback | `MapPicture`, `TrafficRecorder` | `MapModel`, `PlaybackModel` |
| Events, such as formations and holdings | `EventWatcher`, `EventDetector` | `AppModel+Announcements` |
| Goals of the day | `DailyTargets`, `TargetSelection` | `AppModel+Collection`, `CardFace+Targets` |
| New types on their way | `Lookout`, `LongRangePath` | `AppModel+Collection` |
| Collection, points, streak | `AircraftCollection`, `CollectionContents` | `CollectionOverview`, `CollectionPoster`, `CardFace`, `CardInk`, `YearRing` |
| Collection in iCloud | `CollectionCopy` | `AppModel+CollectionCopies` |
| Look up | `VisualContact`, `SkyPosition` | `SightModel`, `SightRenderer` |
| Photos | `LockedPicture`, `PictureStore`, `PhotoAlbum`, `SkyObservation` | `PhotosModel`, `AppModel+Photos`, `PhotoDirection` |
| Sound | `Sound`, `HeardAircraft`, `NoiseForecast` | `ListeningPlace` |
| Upper air | `UpperAir`, `Contrail` | `UpperAirDrawing` |
| Sun and moon | `Ephemeris`, `CelestialCrossing` | `AppModel+Announcements`, `DayLight` |
| Picture of the day | `DailyReport` | `AppModel+Day`, `DayPicture` |
| Voice, notes of the beam | | `AppModel+Voice`, `TrafficCall`, `App/SpokenText.swift`, `AppModel+Sound`, `BeamContacts` |
| Friends | `FriendProfile`, `HandoffLog` | `FriendsModel` |
| Scope in a call | | `AppModel+ScopeCall`, `SharedScope` |
| Followed flight | `FlightFollower` | `AppModel+FollowedFlight`, `FlightActivityContent` |

## What iOS does for the app

All of it is written, but only a device can show whether it works.

| Feature | Use | Code |
| --- | --- | --- |
| Liquid Glass | The tab bar, the toolbars, the sheets, and all buttons and hints on top of the drawings, which fill the screen below them | `RootView`, `glassEffect` in the screens |
| Camera Control | Opens the camera with the names of the aircraft, zooms and takes the photo | `Camera/Camera.swift`, `SightScreen` |
| Camera on the Lock Screen | Takes photos before the phone is unlocked. The app then says which aircraft they show | `Capture`, `LockedPicture` |
| Action button, Siri, Shortcuts | "What is flying over me?", "What was that?" and following a flight, without opening the app, and looking up | `App/Intents/SkyQuestions.swift`, `AppShortcuts.swift` |
| Interactive snippets | The answer to these questions with a card and the buttons "I see it", "Look up" and "Follow" | `App/Intents/AircraftSnippet.swift` |
| Live Activity, Dynamic Island | The followed flight, with countdowns until it is in view and until it lands. Also on an Apple Watch and in CarPlay | `Widgets/FlightActivityWidget.swift` |
| Widgets | The radar on the Home Screen, in StandBy and in CarPlay, and the closest aircraft on the Lock Screen in all three sizes. iOS brings them to the top of a stack when something special flies by | `Widgets/RadarWidget.swift`, `LockScreenView.swift` |
| Controls | Three buttons for Control Center, the Lock Screen and the Action button | `Widgets/NearbyAircraftWidgets.swift` |
| Notifications | For alerts, rare types, the followed flight, handoffs, the Space Station and the picture of the day. Those about a single aircraft show its card. Alerts, rare types and handoffs have the buttons "Look up" and "Follow", and the reminder of the followed flight opens the sight itself. All but the picture of the day are worth nothing later, so they may break through a Focus | `App/Services/NotificationService.swift` |
| Focus | The user chooses for each Focus which notifications appear | `App/Intents/NotificationFilter.swift` |
| Spotlight | Finds the cards | `App/Intents/CardEntity.swift` |
| Visual intelligence | Names the aircraft in view when the user aims it at the sky | `App/Intents/VisualSearch.swift` |
| Siri and the screen | "What is this?" on the page of an aircraft or a card | `App/Intents/ScreenContents.swift` |
| Menu of the icon | "Look up" and "What was that?" | `project.yml`, `AppDelegate` |
| iCloud | The groups of friends, and a copy of the collection, which comes back when the user installs the app again. A silent notification wakes the app up when a friend hands off an aircraft | `CloudKitFriends.swift`, `PhoneServices+iCloud.swift` |
| SharePlay | The same scope for everybody in a FaceTime call | `PhoneServices+SharePlay.swift` |
| Share sheet | Cards, the picture of the day, invitations | `CardScreen`, `DayPictureScreen` |
| Location | What is around the user, only while they use the app or its widgets. If the app gets the approximate location, it says that distances and directions can be wrong | `PhoneServices+Location.swift`, `UserLocation` |
| Compass, gyroscope | Where the user looks | `PhoneServices+Motion.swift` |
| Photo library | Keeps the photos. The app may only add some, and cannot see what is there | `Camera/PhotoLibrary.swift` |
| Speech | Says what comes close, and where the user has to look for it | `Voice.swift` |
| Haptics | Patterns for the first launch, the radar, the sight, a new card and a handoff, and a tap for selections | `Haptics.swift`, `HapticPattern`, `sensoryFeedback` in the screens |
| Audio | Small sounds for what the user does and finds, and on request a note for each aircraft that the beam meets, higher for those that fly higher. There are no files for them, because they are calculated. In silent mode, they are silent, and the music of other apps goes on | `Sounds.swift`, `SoundEffect`, `AppModel+Sound` |
| Background | Alerts, the followed flight and the friends, every 20 minutes at best | `AppModel.refreshInBackground()` |
| Low Power Mode, heat | Half of the frames, and fewer queries | `AppModel.observeEnergySaving()` |
| Accessibility | VoiceOver reads the drawings as lists of aircraft. With Reduce Motion, the scope has no beam, and the map does not fly from place to place | `ScopeScreen`, `MapScreen`, `SightScreen` |

These are left out:

| Feature | Reason |
| --- | --- |
| App for CarPlay | Apple only allows certain kinds of apps, and this is none of them. The widgets and the Live Activity appear there anyway |
| Apps for Apple Watch, iPad and Mac | The app is for the iPhone. The Live Activity and the controls appear on the watch without one |
| Updates of widgets and Live Activities by push notifications | They need a server |
| Game Center | It shows a design of its own on top of the app, and its leaderboards compare everybody in the world, no matter what flies where they live. The groups of friends take its place |
| AlarmKit | An alarm that sounds in spite of silent mode is too much for an aircraft |
| Communication notifications | They show the picture of a person, and the friends here only have a name |
| App Clips, universal links | They need a website |
| In-app purchases, Sign in with Apple | There is nothing to buy, and iCloud already knows who the user is |
| Apple's language model | It invents facts about aircraft. Everything that the app says comes from its data |
| TipKit, other icons | They belong to the design |
| MapKit, WeatherKit | The maps are part of the drawing, and pilots' weather reports are free |
| ARKit | The sight needs the direction of the iPhone and nothing about the room around it. Without ARKit, the camera is free for photos in full size and for the Camera Control |

The extra large widget of iOS 27 needs Xcode 27 and one more family in `RadarWidget`.

## Where the look comes from

Each page is a view that gets everything from a model, so a new look only changes the view. Except for the camera on the Lock Screen, every page has drawings of its own. The package calculates them as data, so tests can check them on any computer. Lists, forms and controls are the standard components of iOS, which bring Liquid Glass, larger text and VoiceOver along. The tests take the pictures of the pages, also on GitHub, as the [README](README.md#tests) describes. They do not compare them with older ones.

| Page | View | Drawing | Test |
| --- | --- | --- | --- |
| First launch | `WelcomeScreen`, `IntroductionPanel` | `Lettering`, `YearRing` | `AppTests` |
| Radar | `ScopeScreen`, `ScopeCanvas` | `ScopeRenderer`, `BeamTurn` | `testRadar` |
| Map, filter, playback | `MapScreen`, `MapCanvas`, `OpeningTransition`, `FilterScreen`, `HeightRangeSlider`, `RecordingsScreen`, `SkyStrip` | `Shared/MapDrawing.swift`, `HeightRange`, `DayLight` | `testRadar` |
| Today | `TodayScreen`, `SkyHeader`, `EventsScreen` | `CardFace+Targets`, `YearRing`, `EventPicture` | `testToday` |
| Picture of the day | `DayPictureScreen` | `DayPicture` | `testToday` |
| Upper air | `UpperAirScreen` | `UpperAirDrawing` | `testToday` |
| Space Station | `SpaceStationScreen` | `SpaceStationDrawing`, `SkyMap` | `testLinks` |
| Collection, a card, the log | `CollectionScreen`, `CardScreen`, `CardView`, `TiltingCard`, `SpotterLogScreen` | `CollectionPoster`, `CardFace`, `Engraving`, `Silhouette` | `testCollection`, `testLinks` |
| Friends | `FriendsScreen`, `FriendsDialView`, `InvitationScreen` | `FriendsDial`, `RaceLine` | `testFriendsAndSettings` |
| Settings | `SettingsScreen`, `RangeSection` | `RangeDial` | `testFriendsAndSettings` |
| Search, an airport | `SearchScreen`, `AirportScreen` | `SkyRecords`, `AirportPlan` | `testSearch` |
| An aircraft | `FlightDetailsScreen`, `FlightHeader`, `HistorySection` | `AircraftPortrait`, `RouteArc`, `SkyDome` | `testLinks` |
| Alerts, sound | `AlertsScreen`, `SoundScreen` | `AircraftSymbol`, `SoundPicture` | `testLinks` |
| Look up, photos, a sighting | `SightScreen`, `SightControls`, `PhotosScreen`, `SightingScreen` | `SightRenderer`, `SightSky`, `CardFace` | `testSight` |
| Widgets, Live Activity, Siri's card | `RadarWidget`, `LockScreenView`, `FlightActivityWidget`, `AircraftSnippet` | `Shared/MapDrawing.swift`, `SkyDome`, `AircraftSymbol` | `testLinks` |
| Camera on the Lock Screen | `Capture/CaptureScreen.swift` | | None, because the simulator has no camera |

The colors are the cases of `LineDrawing.Color`, so a new one applies to the drawings, the pages and the widgets at once. `EveningSky` stands for height: what is low is amber, and what is high is blue. The beam and what it meets have the blue and green light of an old tube. Red is only for the closest aircraft. `CardInk` says which colors a type gets: the rarer it is, the more of the evening sky it has. Glass is only for controls, and never lies on other glass. `HapticPattern` contains everything that the user feels, and `Haptics` plays it. `StrokeFont` contains the letters of the drawings.

## Decisions

**One gateway for all requests.** The servers are free community projects, and the app must never exceed their limits, not even together with its widgets, which run in another process. `RequestGateway` therefore counts every request in a database that both processes share, before it is sent. A server that has problems or asks for a pause is left alone for a while.

**Every server has a worker of its own.** When its server accepts a request, a worker of `AreaPoller` loads the area whose data is the most outdated. The servers have different receivers, so they take turns with each area. A server that has lost its receivers sends empty lists. The other one only relies on them if it has found nothing either. A server that is slow or down only stops its own worker. That one waits longer after every failure, up to a minute, no matter how many areas the map has. If only one area fails, the others are updated as usual. adsb.lol accepts 500 requests per day, or one every three minutes. If it is the only server left, that is enough for the surroundings of the user and the center of the map. When the device is online again, `RequestGateway` forgets the failures and tells everything that waits for another attempt, so that all of it is loaded within seconds.

**Checked with recorded traffic.** The limits of the events, the look-ahead, the wind at altitude, the crossings of the sun and the identification of photos were chosen and tried out with the traffic of several cities. The comments in the code say how often they are right. Estimates such as loudness and wind are rounded, so that they do not look more exact than they are.

**The flight model comes from recorded flights.** The archive of adsb.lol contains the positions of every aircraft for each day. A copy of the engine received an hour of the traffic of December 26, 2026 around each of Los Angeles, Chicago, London and Salt Lake City, with a list every five seconds, and compared its predictions with where the aircraft really went. The time constants of turns, the speeds on an approach and the rules that choose a runway are the values with the smallest errors. These are the mean errors of 43,000 predictions, in nautical miles:

| After | 10 s | 30 s | 60 s | 120 s |
| --- | --- | --- | --- | --- |
| Straight line | 0.019 | 0.126 | 0.43 | 1.41 |
| Flight model | 0.011 | 0.085 | 0.32 | 1.16 |

After half a minute, four fifths of the remaining error come from the third of the aircraft that turn or are about to turn. The data does not say how long a turn will last.

**Leaving and returning.** While the app is open, the engine and everything that connects it to iOS run in tasks of their own, which `AppModel` cancels when the user leaves the app. The engine then stores its data and closes its databases. iOS terminates an app that is suspended with an open database in a shared folder, so a background task keeps the app awake until then. Outside of that time, a database is only open during an access. When the user returns, each task waits for the end of its own last run and not for that of the others. If iOS does not answer one of them, for example because it still waits for the user, the radar works all the same.

**Views cannot bypass the models.** Most of the engine is declared as `package`. A view only sees what it displays and the few functions that stand for something the user does, such as following a flight.

**Time is a parameter.** The engine and the models take the clock and the executor from a `CoreEnvironment`. The tests replace them with a simulated clock and a single thread, on which an hour takes a fraction of a second and every run has the same order.

**Drawings are data.** The scope, the sight, the cards, the picture of the day and the upper air consist of a `LineDrawing`, a list of lines and areas that the app only has to copy to the screen. The tests check what the user sees, and `StrokeFont` makes the letters look the same everywhere. Only the map uses the paths and symbols of SwiftUI.

**Only what the user has seen counts.** The comparison with friends contains no points for aircraft that have only been on the radar, and the app accepts a sighting only while the aircraft is in view. How rare a type is follows from how many aircraft of it fly on an average day. The goals of a day are chosen from what comes into view at that place, so that an easy, a medium and a hard one are possible everywhere. A streak survives one missed day a week.

**Friends without a server.** A group is a zone of iCloud that its owner shares by a link. If the link gets into the wrong hands, the owner makes a new one, and everybody has to join again. To remove a single person would not help, because they could open the old link once more. Every device writes a single encrypted entry, its `FriendProfile`, so there are no conflicts, and a new entry replaces the old one. Anybody can look up where an aircraft was at a certain second, so the friends only get the day of a find. The place of the user is shared only if they want that, and rounded to about six miles. What the user changes is shared at once, also if they leave the app right after it.

**The collection outlives the app.** Every installation of the app keeps a copy of its collection in the key-value storage of the user's iCloud, and adds what is in the copies of the others. If two of them know a type, the earlier date counts, and a goal counts once, so it does not matter in which order they join. Each writes only its own copy. After the first time, it also removes the others, because they can be from an installation that the user has deleted. An iPhone that still needs its copy stores it again. iCloud accepts a megabyte. That is enough for all types of the world, but not for photos.

**The direction identifies a photo.** An aircraft on a photo is often only a few pixels long, so the app does not look at the picture. It knows where the user is, where the camera looked and what was there. `PhotoDirection` ranks the aircraft by how well they fit, with the usual error of a compass. If the user corrects the app, the sighting, its points and its goals move to the right aircraft. The points for a handoff remain, because the friend may already have got theirs.

**A photo cannot be taken again.** `PhotosModel` stores the file of the camera before it does anything else with it, and deletes it only when the photo library of the user has accepted it. Until then, the page of the photo says that it is only in the app. The camera on the Lock Screen works in the same way. Its pictures reach the app one by one, so that one with a problem does not hold up the others. The file contains no location, so a photo that the user shares does not tell where they live.

**Warnings of the sun.** Wherever the app leads the eyes of the user close to the sun, it says that they must not look at it. Aircraft that cross the sun only appear if the user has turned that on.

**Four databases.** `user.sqlite` contains what cannot be replaced: the collection, the spotter log, the alert rules and the followed flight. It is part of the backup of the device, and the engine keeps a copy in case the file is damaged. `photos.sqlite` contains the photos of the cards and has no copy. `cache.sqlite` and `recording.sqlite` can be deleted at any time. The folder `Pictures` contains the photos that are not in the photo library yet. When the device is full, the app cannot store anything new, but it can still read all of this.

**Small values are files.** iOS can launch the app before the user has unlocked the phone for the first time after a restart. `UserDefaults` would look empty then, as if the user were new. `ValueStorage` says that it cannot be read, and the app tries it again later. When the device is full, it remembers the values for as long as the app runs, and writes them later. The app says so if the user has changed something.

**The atlas is a database, too.** Airports, airlines, aircraft types, cities and coasts are in a read-only SQLite file that `Tools/atlas` creates. A map reads only the lines that it shows. For the search, the file contains every name without accents and in other common spellings, so that `Zuerich`, `st louis` and `Copenhagen` lead to the right airports.

**Rounded locations.** Before a location becomes part of a request, `CoarseCoordinate` rounds it to two decimals, which is about half a mile. When the user withdraws the permission, the engine deletes the last location, all stored responses, the recorded traffic and the statistics from which the goals of the day are chosen. The alerts, the spotter log, the collection and the photos on the cards belong to the user and remain. Together with a public archive of the traffic, their times would tell where the user was, so they only leave the device in its backup and with the copy of the collection in the user's iCloud. A place that the user has chosen to observe instead of their location is a setting and remains as well.

**SQLite without a wrapper library, and no other dependencies.** The engine needs a few dozen queries, so fewer than 400 lines of its own are easier to maintain than a dependency.

## Tests

- Every suite describes one type or feature. The names of the tests are sentences about it.
- `SimulatedPhone` runs the whole app without its views. It implements `DeviceServices`, and tests let it lose the network, withdraw the permission, turn, take photos, call friends, open and leave the app, or terminate it. `SimulatedCloud` connects several of them. `Simulation` executes the main actor as well. Swift has no official way to do that, so it uses a hook of the runtime.
- `SimulatedNetwork` stands in for all servers. It can be slow, broken or offline, and it reports every request that breaks a limit.
- `Demo` fills the app with simulated traffic, a collection of some weeks and three friends, so that every page has something to show. `PageTests` takes the pictures of the pages with it. It runs with the real clock, and nothing of it is part of the app.
- `ChaosTests` and `AppChaosTests` do all of this in random order for hours of simulated time, and check that the engine and the app recover. `CHAOS_SEEDS=100` runs more of them. A seed that fails always fails in the same way.
- `RecordedFlightTests` compare the predictions with what 1,150 aircraft really did, so that a change of the flight model does not make them worse unnoticed. Two complete lists of real traffic, from Los Angeles and London, are followed from the decoder to the predicted landings.
- The engine is a port of a widget in JavaScript. `Resources/Reference` contains thousands of its inputs and results. Where the engine is different on purpose, the test says why.
- `Benchmarks` measure the work for 5,000 aircraft, and for 20,000 on a map of a continent: `BENCHMARK=1 swift test -c release -Xswiftc -enable-testing --filter Benchmarks`.

## Adding something

- **Something to feel** is a `HapticPattern`, and something to hear is a `SoundEffect`. A selection or a switch uses the feedback of iOS instead.
- **A feature of the engine** that depends on the traffic is a function of a `SkyScene` or a `TrackSnapshot`, like `overheadPasses`. What the user sees or hears themselves is in `AircraftCore.ownScene`. The other scene, `scene`, can be the one above a friend. If it has to remember something, it is an actor with an `AsyncCurrentValue`, like `SpotterLog`.
- **Data for a page** that is only loaded while the page is open is an `AsyncStream`, like `flightDetails(of:)`. It ends when the page disappears.
- **Something that goes on while the app is open** is a function in the list of `AppModel.startForegroundTasks()`. A sequence of iOS goes through `AsyncStream(from:)`, because iOS does not promise that it ends together with its reader.
- **A server** is a case of `FeedProvider` or a small service with a `RequestPolicy`, like `WeatherService`.
- **Something that iOS does for the app** is a function of `DeviceServices`. The compiler then asks for it in `PhoneServices`, `SimulatedPhone` and `DemoServices`.
- **A place that something outside of the app opens** is a case of `DeepLink`.
- **A question for Siri** is a function of `AppModel`, like those in `AppModel+Questions`, and an App Intent that puts the answer into words.
- **A notification** is a case of `NotificationKind` and a function of `DeviceServices`. The Focus filter then asks for a switch.
- **A screen** gets its values and functions from a model. `Names.swift` and `Formatting.swift` contain the words for the values of the engine. `PageTests` should open it.
- **A page on top of the tabs** is a case of `AppModel.Page`. iOS shows only one at a time, so a view should not have a sheet of its own. Only the sight has one, for its photos, because it covers all pages. When a page leads to another one, the sheet stays open and shows that one. `RootView` knows how high the sheet of each page is.
- **A drag on a part of a page that scrolls** is a `PanGesture`. It decides with the first movement whether that belongs to the part or to the page.
- **Something that the user wants and that can fail** says so with a `Failure` on its page. If the page may be closed by then, it is a case of `AppModel.Problem`.
- **A setting** is a property of `AppSettings`. An older file without it keeps all other settings.

## Limits

- iOS runs the app in the background every 20 minutes at best. Alerts within seconds would need a server that sends push notifications.
- In the background, iOS does not report the location. Alerts then refer to the last known one.
- Widgets only ask the servers and not the receiver of the user, because it is not certain whether iOS lets them use the local network.
- The photos on the cards, the spotter log and the alert rules are part of the backup of the iPhone, but they are lost when the user deletes the app.
- Whoever collects with two iPhones and takes back a sighting has to do that on both. Even then, the day can still count for the streak.
- When the user signs in to another account of iCloud, the collection on the iPhone and the one of that account are joined.
- Whoever deletes the app without leaving the groups of their friends stays in them. After four weeks, the others do not use their place any more.
- After a restart of the app, it does not know any more which aircraft could have been on a photo, so the user cannot choose another one. They can still say on the card that they have not seen the type.
- The Live Activity of a flight is updated while the app is open and when iOS runs it in the background. In between, it continues with the last prediction and turns pale after six minutes.
- The free feeds have no timetables, delays or photos.
- adsb.lol plans to require a key for its API. It is meant for people who share the data of a receiver. Without one, adsb.fi will be the only server.
- Many airlines use callsigns that differ from the flight number, such as `BAW4K`. The feeds only contain the callsign, so such a flight cannot be found by the number on the ticket.
- Every device asks the servers by itself, every few seconds while the app is open. The volunteers who run them can bear that for some hundred users. For many thousands, the app needs a server of its own that asks once for everybody, as another case of `FeedProvider`.
