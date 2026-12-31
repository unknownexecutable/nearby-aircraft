import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The temperature and the wind high above the user.
struct UpperAirScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        NavigationStack {
            ScrollView {
                // The aircraft move all the time.
                TimelineView(.periodic(from: .now, by: 1)) { timeline in
                    let time = model.clock.timestamp(of: timeline.date)
                    if let drawing = model.upperAirDrawing(at: time, texts) {
                        Canvas { @Sendable context, size in
                            context.scaleBy(
                                x: size.width / UpperAirDrawing.size.width,
                                y: size.height / UpperAirDrawing.size.height
                            )
                            context.draw(drawing.drawing)
                        }
                        .aspectRatio(UpperAirDrawing.size, contentMode: .fit)
                        .accessibilityElement()
                        .accessibilityLabel("Temperature and wind")
                        .accessibilityValue(model.upperAir.value.map(summary) ?? "")
                    } else {
                        ContentUnavailableView(
                            "Not enough aircraft",
                            systemImage: "wind",
                            description: Text(
                                """
                                At least 40 of them have to fly above \
                                \(model.settings.units.text(length: UpperAir.altitudes.lowerBound)), at different altitudes.
                                """
                            )
                        )
                    }
                }
                Text(
                    """
                    Most aircraft send two altitudes, one from the pressure of the air and one from satellites. Cold air is \
                    denser, so the two drift apart with the height. From that, the app calculates the temperature. Some \
                    aircraft also send the wind. Where they do not, the app estimates it from the differences between \
                    places, and shows it paler.
                    """
                )
                .font(.footnote)
                .foregroundStyle(.secondary)
                .padding()
            }
            .background(Color(.background))
        }
    }

    private func texts(for air: UpperAir) -> UpperAirDrawing.Texts {
        let units = model.settings.units
        return UpperAirDrawing.Texts(
            title: String(localized: "Upper air"),
            source: String(localized: "Measured by \(air.aircraftCount) aircraft"),
            contrails: String(localized: "Contrails"),
            possibleContrails: String(localized: "Contrails possible"),
            altitude: { units.text(length: $0) },
            temperature: { units.text(celsius: $0) },
            wind: { units.text(wind: $0) }
        )
    }

    /// For those who cannot see the drawing.
    private func summary(of air: UpperAir) -> String {
        let units = model.settings.units
        return stride(from: UpperAir.altitudes.lowerBound, through: UpperAir.altitudes.upperBound, by: 4000).map {
            altitude in
            let wind = air.wind(at: altitude).map(units.text(wind:))
            return [units.text(length: altitude), units.text(celsius: air.temperature(at: altitude)), wind]
                .compactMap(\.self).joined(separator: ", ")
        }.joined(separator: "; ")
    }
}
