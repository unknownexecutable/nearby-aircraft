import Foundation
import NearbyAircraftTestKit
import Observation
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Playback", .onSimulatedPhone)
struct PlaybackModelTests {
    private let phone: SimulatedPhone

    init() throws { phone = try SimulatedPhone() }

    @Test("plays a recording, and loads the one of another area when the user moves the map")
    func playsRecording() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(300)
            try await map.play(start...phone.date)
            let playback = try #require(map.playback)
            #expect(playback.isPlaying)
            #expect(try #require(phone.mapSnapshot.frame).symbols.count > 3)

            playback.speed = .x60
            try await phone.wait(1)
            #expect(map.picture.value == nil, "Nobody can see the live traffic.")
            #expect(abs(playback.position - 0.2) < 0.05)
            #expect(!map.isStill)
            playback.isPlaying = false
            playback.position = 0.5
            try await phone.wait(5)
            #expect(abs(playback.position - 0.5) < 1e-6)
            #expect(map.isStill)

            map.show(Coordinate(clampingLatitude: 40, longitude: -120), isAnimated: false)
            #expect(!playback.recording.covers(map.viewport))
            try await phone.wait(1)
            #expect(playback.recording.covers(map.viewport))
            #expect(abs(playback.position - 0.5) < 1e-6)
            map.stopPlayback()
            try await phone.wait(1)
            #expect(map.picture.value != nil)
        }
    }

    @Test("plays the recording of the area where it comes to rest, wherever it has been in between")
    func ignoresPlacesOnTheWay() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(300)
            try await map.play(start...phone.date)
            let playback = try #require(map.playback)
            map.pan(by: CGSize(width: -1000, height: 0))
            try await phone.wait(0.1)
            map.pan(by: CGSize(width: 1000, height: 0))
            for _ in 0..<20 {
                #expect(playback.recording.covers(map.viewport))
                try await phone.wait(0.1)
            }
        }
    }

    @Test("keeps its recording if the map returns while that of another place is being loaded")
    func ignoresLateRecording() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(300)
            try await map.play(start...phone.date)
            let playback = try #require(map.playback)
            // The loading begins after 0.2 seconds and takes some milliseconds.
            for delay in stride(from: 0.195, to: 0.225, by: 0.001) {
                map.pan(by: CGSize(width: -1000, height: 0))
                try await phone.wait(delay)
                map.pan(by: CGSize(width: 1000, height: 0))
                try await phone.wait(0.5)
                #expect(playback.recording.covers(map.viewport), "\(delay)")
            }
        }
    }

    @Test("loads a recording in parts if it is too large for the memory")
    func playsInParts() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(600)
            try await map.play(start...phone.date, maximumPositionCount: 300)
            let playback = try #require(map.playback)
            #expect(playback.recording.period.upperBound < start + 400)
            for _ in 0..<55 {
                try await phone.wait(1)
                #expect(try #require(phone.mapSnapshot.frame).symbols.count > 3, "\(playback.position)")
            }
            for position in [0.95, 0.05, 0.6] {
                playback.position = position
                try await phone.wait(1)
                #expect(try #require(phone.mapSnapshot.frame).symbols.count > 3, "\(position)")
            }
            let partStart = playback.recording.period.lowerBound
            map.pan(by: CGSize(width: 1000, height: 0))
            try await phone.wait(1)
            #expect(playback.recording.covers(map.viewport))
            #expect(playback.recording.period.lowerBound == partStart, "It does not load the parts before.")
            playback.speed = .x60
            try await phone.wait(10)
            #expect(playback.position == 1)
            #expect(map.isStill)
        }
    }

    @Test("stops at the end of a recording, and then begins again")
    func endsPlayback() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(60)
            try await map.play(start...start + 60)
            let playback = try #require(map.playback)
            playback.speed = .x30
            try await phone.wait(1.5)
            #expect(!map.isStill)
            // A view only draws again if it hears of a change.
            let hasChanged = Locked(false)
            withObservationTracking {
                _ = map.isStill
            } onChange: {
                hasChanged.withLock { $0 = true }
            }
            try await phone.wait(0.6)
            #expect(hasChanged.value)
            #expect(map.isStill)
            #expect(playback.position == 1)
            playback.isPlaying = true
            try await phone.wait(0.2)
            #expect(!map.isStill)
            // The simulation gives every step of the other tasks some time, too.
            #expect((0.1...0.25).contains(playback.position))
        }
    }

    @Test("pauses a recording while the map is not visible")
    func pausesPlayback() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(300)
            try await map.play(start...phone.date)
            let playback = try #require(map.playback)
            try await phone.wait(10)
            phone.leaveApp()
            try await phone.wait(60)
            phone.openApp()
            try await phone.wait(1)
            #expect(!playback.isPlaying)
            #expect(abs(playback.position - 100.0 / 300) < 0.01)
            playback.isPlaying = true
            try await phone.expectOrderlyExit()
        }
    }

    @Test("does not follow an aircraft any more when the playback begins")
    func stopsFollowing() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            let track = try #require(phone.app.scene.value?.flights.first { $0.track.groundSpeed > 200 }).track
            map.keepCentered(track, isAnimated: false)
            try await phone.wait(60)
            try await map.play(start...phone.date)
            let center = phone.mapSnapshot.viewport.center
            try await phone.wait(20)
            #expect(phone.mapSnapshot.viewport.center == center)
        }
    }

    @Test("shows the traffic where the map stops when it no longer follows an aircraft")
    func loadsTrafficAfterFollowing() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            let track = try #require(phone.app.scene.value?.flights.first { $0.track.groundSpeed > 200 }).track
            try await phone.wait(60)
            map.show(Coordinate(clampingLatitude: -70, longitude: 0), isAnimated: false)
            try await map.play(start...phone.date)
            map.keepCentered(track, isAnimated: true)
            try await phone.wait(0.5)
            map.select(nil)
            try await phone.wait(2)
            #expect(try #require(map.playback).recording.covers(map.viewport))
        }
    }

    @Test("plays the recording that was chosen last, also if another one is being loaded for a new area")
    func playsLatestRecording() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(300)
            try await map.play(start...start + 60)
            map.show(Coordinate(clampingLatitude: 40, longitude: -120), isAnimated: false)
            try await map.play(start + 120...start + 180)
            try await phone.wait(5)
            #expect(map.playback?.recording.period == start + 120...start + 180)

            map.show(.sanFrancisco, isAnimated: false)
            map.stopPlayback()
            try await phone.wait(5)
            #expect(map.playback == nil)
        }
    }

    @Test(
        "plays the recording of the area to which the user moves the map while it is loaded",
        arguments: 1...10 as ClosedRange<UInt64>
    )
    func followsMapWhileLoading(seed: UInt64) throws {
        let phone = try SimulatedPhone(seed: seed)
        try phone.run {
            phone.openApp()
            let start = phone.date
            try await phone.wait(60)
            let map = phone.app.map
            let task = phone.startTask { try? await map.play(start...start + 60) }
            // This takes about as long as the recording needs.
            _ = try await phone.app.core.recorder.periods()
            map.pan(by: CGSize(width: 9000, height: 0))
            await task.value
            try await phone.wait(1)
            #expect(try #require(map.playback).recording.covers(map.viewport))
        }
    }

    @Test("does not begin a playback that the user has cancelled")
    func cancelsPlayback() throws {
        try phone.withMap { [phone] map in
            let start = phone.date
            try await phone.wait(60)
            let task = phone.startTask { try? await map.play(start...start + 60) }
            task.cancel()
            await task.value
            #expect(map.playback == nil)
        }
    }
}
