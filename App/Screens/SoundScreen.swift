import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// What the user has just heard, and when it will be quiet.
struct SoundScreen: View {
    @Environment(AppModel.self) private var model
    /// `nil` until the traffic is known.
    @State private var aircraft: [HeardAircraft]?

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            TimelineView(.periodic(from: .now, by: 1)) { timeline in
                let time = model.clock.timestamp(of: timeline.date)
                List {
                    Section("What was that?") { heardAircraft(at: time) }
                    if let scene = model.ownScene {
                        let forecast = scene.noiseForecast(above: model.settings.listeningPlace.audibleLevel)
                        QuietSection(forecast: forecast, time: time)
                    }
                    Picker("I am", selection: $model.settings.listeningPlace) {
                        ForEach(ListeningPlace.allCases, id: \.self) { Text($0.name).tag($0) }
                    }
                }
            }
            .navigationTitle("Sound")
        }
        .foregroundTask {
            // Right after the launch, the first scan takes a moment.
            while aircraft == nil, !Task.isCancelled {
                aircraft = await model.core.heardAircraft()
                if aircraft == nil { try? await Task.sleep(for: .seconds(1)) }
            }
        }
    }

    @ViewBuilder
    private func heardAircraft(at time: Timestamp) -> some View {
        if let aircraft {
            let audible = aircraft.filter { $0.level > model.settings.listeningPlace.audibleLevel }
            if audible.isEmpty { Text("Probably no aircraft") }
            if let loudest = audible.first {
                SoundPictureView(picture: SoundPicture(of: loudest))
                    .id(loudest.id)
                    .listRowInsets(EdgeInsets())
                    .listRowBackground(Color(.background))
            }
            ForEach(audible.prefix(3)) { aircraft in
                Button {
                    model.page = .aircraft(aircraft.id)
                } label: {
                    HeardAircraftRow(aircraft: aircraft, time: time)
                }
            }
        } else {
            SurroundingsPlaceholder(surroundings: model.surroundings)
        }
    }
}

private struct HeardAircraftRow: View {
    let aircraft: HeardAircraft
    let time: Timestamp
    @Environment(AppModel.self) private var model

    var body: some View {
        let units = model.settings.units
        let age = Duration.seconds(max(0, time - aircraft.time)).formatted(.units(width: .wide, maximumUnitCount: 1))
        let distance = "\(units.text(distance: aircraft.position.distance)) \(aircraft.position.bearing.compassText)"
        LabeledContent {
            Text(aircraft.level.levelText)
        } label: {
            HStack(spacing: 10) {
                AircraftSymbolView(track: aircraft.track, altitude: .feet(aircraft.altitude))
                Text(verbatim: [aircraft.track.name, aircraft.track.type.string].joined(separator: "  "))
            }
            Text("\(age) ago, \(distance), \(units.text(length: aircraft.altitude))")
            let delay = Duration.seconds(aircraft.delay).formatted(.units(width: .wide))
            let flownDistance = units.text(distance: SoundPicture(of: aircraft).flownDistance)
            Text("The sound took \(delay). In that time, the aircraft flew \(flownDistance).")
        }
    }
}

/// Shows again and again how the sound has come to the user.
private struct SoundPictureView: View {
    let picture: SoundPicture
    @State private var start = Date.now
    @Environment(\.accessibilityReduceMotion) private var reducesMotion

    private static let travelTime: Seconds = 2.6
    /// Including the pause before the next time.
    private static let period: Seconds = 5.2

    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: reducesMotion)) { timeline in
            let time = timeline.date.timeIntervalSince(start).truncatingRemainder(dividingBy: Self.period)
            LineDrawingCanvas(
                drawing: picture.drawing(at: reducesMotion ? 1 : max(0, time) / Self.travelTime),
                size: SoundPicture.size
            )
        }
        .clipped()
        .accessibilityHidden(true)
        .task {
            guard !reducesMotion else { return }
            // The user feels the sound when it arrives, but only the first time.
            guard (try? await Task.sleep(for: .seconds(Self.travelTime))) != nil else { return }
            Haptics.play(.echo)
        }
    }
}

private struct QuietSection: View {
    let forecast: NoiseForecast
    let time: Timestamp
    @Environment(AppModel.self) private var model

    var body: some View {
        Section("Quiet") {
            if let quiet = forecast.quietPeriod(after: time) {
                let isNow = quiet.lowerBound <= time
                CountdownRow(
                    title: !isNow
                        ? "Quiet from" : forecast.isEndKnown(of: quiet) ? "Quiet until" : "Quiet at least until",
                    date: model.clock.date(of: isNow ? quiet.upperBound : quiet.lowerBound)
                )
            } else {
                Text("Not in the next few minutes")
            }
            ForEach(forecast.noises.filter { $0.period.upperBound > time }) { noise in
                SoonRow(
                    track: noise.track,
                    title: "\(noise.track.name), \(noise.level.levelText)",
                    date: model.clock.date(of: noise.period.lowerBound)
                )
            }
        }
    }
}

extension Double {
    /// Such as `about 65 dB`. The level is an estimate.
    fileprivate var levelText: String { String(localized: "about \(Int((self / 5).rounded()) * 5) dB") }
}
