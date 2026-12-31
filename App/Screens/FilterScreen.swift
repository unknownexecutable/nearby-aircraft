import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// Chooses which aircraft the map shows.
struct FilterScreen: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        NavigationStack {
            Form { FilterFields(filter: $model.settings.mapFilter, units: model.settings.units) }
                .navigationTitle("Filter")
                .navigationSubtitle(subtitle)
                .toolbar {
                    Button("Reset") { model.settings.mapFilter = TrackFilter() }
                        .disabled(model.settings.mapFilter.isEmpty)
                }
        }
        .presentationDetents([.medium, .large])
    }

    /// How many aircraft are left on the map behind the page.
    private var subtitle: Text { Text("\(model.map.picture.value?.aircraft.count ?? 0) aircraft on the map") }
}

/// The fields of a filter for the map or for an alert.
struct FilterFields: View {
    @Binding var filter: TrackFilter
    let units: UnitSystem

    var body: some View {
        Section("Aircraft") {
            ForEach(AircraftGroup.allCases, id: \.self) { group in
                Toggle(isOn: $filter[includes: group]) {
                    HStack(spacing: 14) {
                        TypeSymbol(type: group.exampleType) { EmptyView() }
                        Text(group.name)
                    }
                }
            }
            Toggle(isOn: $filter.isInDistress) {
                HStack(spacing: 14) {
                    TypeSymbol(type: nil) { Image(systemName: "exclamationmark.triangle") }
                    Text("Emergencies only")
                }
            }
        }
        Section("Altitude") { HeightRangeSlider(range: $filter.heights, units: units) }
        Section("Speed (\(units.speedUnit.symbol))") {
            NumberField("Lowest", value: $filter.minimumSpeed[knotsIn: units])
            NumberField("Highest", value: $filter.maximumSpeed[knotsIn: units])
        }
        Section {
            TextField("Types, such as B73*, A388", value: $filter.typeNames, format: .nameList)
            TextField("Flights or registrations", value: $filter.flightNames, format: .nameList)
            TextField("Airlines, such as UAL, DLH", value: $filter.airlineCodes, format: .nameList)
            TextField("Countries, such as US, DE", value: $filter.countryCodes, format: .nameList)
        } header: {
            Text("Names")
        } footer: {
            Text("A question mark stands for any character, and a star at the end for any continuation.")
        }
        .textInputAutocapitalization(.characters)
        .autocorrectionDisabled()
    }
}

struct NumberField: View {
    private let title: LocalizedStringKey
    @Binding private var value: Double?

    init(_ title: LocalizedStringKey, value: Binding<Double?>) {
        self.title = title
        _value = value
    }

    var body: some View {
        TextField(title, value: $value, format: .number.precision(.fractionLength(0...1))).keyboardType(.decimalPad)
    }
}
