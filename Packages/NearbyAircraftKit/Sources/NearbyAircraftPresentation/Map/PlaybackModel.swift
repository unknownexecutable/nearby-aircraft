import Foundation
import NearbyAircraftCore
import Observation

/// A recording that is played on the map.
@MainActor @Observable
public final class PlaybackModel {
    /// Only a part of the period if there is too much traffic for the memory of the device.
    private(set) var recording: TrafficRecording { didSet { scheduleNextStep() } }
    private(set) var clock: PlaybackClock { didSet { clockDidChange() } }

    @ObservationIgnored private let core: AircraftCore
    @ObservationIgnored private let maximumPositionCount: Int
    @ObservationIgnored private var viewport: MapViewport
    @ObservationIgnored private var loadingTask: Task<Void, Never>?
    @ObservationIgnored private var nextStep: Task<Void, Never>?

    /// How long before the end of a part the next one is loaded, which takes about half a second.
    private static let preloadDuration: Seconds = 3

    init(
        _ period: ClosedRange<Date>,
        on viewport: MapViewport,
        maximumPositionCount: Int,
        core: AircraftCore
    ) async throws {
        recording = try await core.recorder.recording(of: period, on: viewport, maximumCount: maximumPositionCount)
        clock = PlaybackClock(for: period)
        self.viewport = viewport
        self.core = core
        self.maximumPositionCount = maximumPositionCount
    }

    private var now: Timestamp { core.environment.clock.now }

    // MARK: Controls

    public var isPlaying: Bool {
        get { clock.isPlaying(at: now) }
        set { if newValue { clock.play(at: now) } else { clock.pause(at: now) } }
    }

    /// From 0 at the start of the recording to 1 at its end.
    public var position: Double {
        get { clock.position(at: now) }
        set { clock.seek(toPosition: newValue, at: now) }
    }

    public var speed: PlaybackClock.Speed {
        get { clock.speed }
        set { clock.setSpeed(newValue, at: now) }
    }

    /// The whole recording.
    public var period: ClosedRange<Date> { clock.period }

    /// The date in the recording.
    public var date: Date { clock.date(at: now) }

    private func clockDidChange() {
        load(for: viewport)
        scheduleNextStep()
    }

    /// Loads the next part, or pauses at the end. Without that change, a view would not notice that it needs no more frames.
    private func scheduleNextStep() {
        nextStep?.cancel()
        guard let end = clock.time(of: recording.period.upperBound) else { return }
        let isLastPart = recording.period.upperBound >= clock.period.upperBound
        nextStep = core.environment.startMainTask { [self] in
            // A moment later than necessary, so that ``isLoaded`` has changed.
            let time = isLastPart ? end : end - Self.preloadDuration + 0.1
            guard (try? await core.environment.clock.sleep(for: time - now)) != nil else { return }
            if isLastPart { isPlaying = false } else { load(for: viewport) }
        }
    }

    // MARK: Loading

    /// Loads the traffic that the map shows, unless the recording contains it.
    func load(for viewport: MapViewport) {
        self.viewport = viewport
        // It can be for a place that the map has already left again.
        loadingTask?.cancel()
        guard !isLoaded else { return }
        loadingTask = core.environment.startMainTask { [self] in
            do {
                // The user may still be moving the map or the slider.
                try await core.environment.clock.sleep(for: 0.2)
                var recording = recording
                if !recording.covers(viewport) {
                    recording = try await part(from: recording.period.lowerBound, on: viewport)
                }
                // There is too much traffic for the memory of the device.
                if !recording.period.contains(nextDate) { recording = try await part(from: date, on: viewport) }
                try Task.checkCancellation()
                self.recording = recording
            } catch is CancellationError {
                // There is a newer task, or the playback is over.
            } catch {
                core.environment.logError("The recording cannot be loaded: \(error)")
            }
        }
    }

    private var isLoaded: Bool { recording.covers(viewport) && recording.period.contains(nextDate) }

    private var nextDate: Date { clock.date(at: now + Self.preloadDuration) }

    private func part(from start: Date, on viewport: MapViewport) async throws -> TrafficRecording {
        let period = start...clock.period.upperBound
        return try await core.recorder.recording(of: period, on: viewport, maximumCount: maximumPositionCount)
    }

    func close() {
        loadingTask?.cancel()
        nextStep?.cancel()
    }
}
