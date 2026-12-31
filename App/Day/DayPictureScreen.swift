import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// All traffic of the day in one picture, which the user can share.
struct DayPictureScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.accessibilityReduceMotion) private var reducesMotion
    @State private var image: UIImage?
    @State private var isComplete = false
    @State private var isUnavailable = false
    @State private var failure: Failure?

    var body: some View {
        NavigationStack {
            ZStack {
                Color(.background).ignoresSafeArea()
                if isUnavailable {
                    ContentUnavailableView(
                        "There is no picture of today",
                        systemImage: "photo",
                        description: Text(
                            """
                            It needs your location, a radius of at least \(minimumRadius) and a recording of 24 hours. The \
                            radius and the recording are in the settings.
                            """
                        )
                    )
                } else if let image {
                    Image(uiImage: image).resizable().aspectRatio(contentMode: .fit)
                        .accessibilityLabel("The paths of all aircraft around you since midnight")
                }
            }
            .toolbar {
                if let picture {
                    ShareLink(item: picture, preview: SharePreview("Picture of the day", image: picture))
                }
            }
            .task { await develop() }
            .sensoryFeedback(.success, trigger: isComplete) { _, isComplete in isComplete }
            .onChange(of: isComplete) { if isComplete { model.play(.complete) } }
            .alert(for: $failure)
        }
    }

    private var minimumRadius: String { model.settings.units.text(distance: Double(DayPicture.minimumRadius)) }

    /// What the user can share, as soon as it is complete.
    private var picture: Image? { isComplete ? image.map(Image.init(uiImage:)) : nil }

    /// Shows the picture while it is drawn, the oldest traffic first.
    private func develop() async {
        do {
            let units = model.settings.units
            guard let picture = try await model.dayPicture({ DayPicture.Texts(of: $0, receivedFor: $1, units) }) else {
                isUnavailable = true
                return
            }
            let canvas = DayPictureCanvas(picture)
            while let next = await canvas.drawNextLayer() {
                if !reducesMotion { try await Task.sleep(for: .milliseconds(60)) }
                if !reducesMotion || next.isLast { image = next.image }
                isComplete = next.isLast
            }
        } catch is CancellationError {
            // The user has closed the page.
        } catch {
            failure = Failure("The traffic of the day cannot be read.", error)
        }
    }
}

extension DayPicture.Texts {
    fileprivate init(of report: DailyReport, receivedFor duration: Seconds, _ units: UnitSystem) {
        var facts: [(String, String)] = []
        if let type = report.types.first { facts.append((String(localized: "Rarest"), type.name)) }
        if let fastest = report.log.fastest {
            facts.append((String(localized: "Fastest"), "\(fastest.name), \(units.text(speed: fastest.value))"))
        }
        if let lowest = report.log.lowest {
            facts.append((String(localized: "Lowest"), "\(lowest.name), \(units.text(altitude: .feet(lowest.value)))"))
        }
        let duration = Duration.seconds(duration)
            .formatted(.units(allowed: [.hours, .minutes], width: .abbreviated, maximumUnitCount: 2))
        facts.append((String(localized: "Received for"), duration))
        self.init(
            date: report.date.formatted(date: .abbreviated, time: .omitted),
            counts: [
                (report.log.aircraftCount.formatted(), String(localized: "Aircraft")),
                (report.types.count.formatted(), String(localized: "Types")),
                (report.newTypes.count.formatted(), String(localized: "New")),
            ],
            facts: facts
        )
    }
}
