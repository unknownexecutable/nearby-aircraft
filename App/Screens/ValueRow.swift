import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// A row with a title and a value. Without a value there is no row.
struct ValueRow: View {
    private let title: LocalizedStringKey
    private let value: String?

    init(_ title: LocalizedStringKey, _ value: String?) {
        self.title = title
        self.value = value
    }

    fileprivate var hasValue: Bool { !(value ?? "").isEmpty }

    var body: some View {
        if let value, hasValue { LabeledContent(title, value: value) }
    }
}

/// A section of rows. If none of them has a value, there is no section.
struct ValueSection: View {
    private let title: LocalizedStringKey
    private let rows: [ValueRow]

    init(_ title: LocalizedStringKey, _ rows: [ValueRow]) {
        self.title = title
        self.rows = rows.filter(\.hasValue)
    }

    var body: some View {
        if !rows.isEmpty { Section(title) { ForEach(rows.indices, id: \.self) { rows[$0] } } }
    }
}

/// Something that happens at a certain time.
struct CountdownRow: View {
    let title: LocalizedStringResource
    let date: Date

    var body: some View {
        LabeledContent {
            CountdownText(date: date)
        } label: {
            Text(title)
        }
    }
}

/// What an aircraft will do soon. A tap opens its page.
struct SoonRow: View {
    let track: Track
    let title: LocalizedStringResource
    let date: Date
    @Environment(AppModel.self) private var model

    var body: some View {
        Button {
            model.page = .aircraft(track.address)
        } label: {
            HStack(spacing: 12) {
                AircraftSymbolView(track: track)
                CountdownRow(title: title, date: date)
            }
        }
    }
}
