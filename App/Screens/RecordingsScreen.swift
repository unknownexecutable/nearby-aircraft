import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI

/// The periods that can be played.
struct RecordingsScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var periods: [RecordedPeriod] = []
    /// The one that is being loaded.
    @State private var selection: RecordedPeriod?
    @State private var isConfirmingRemoval = false
    @State private var failure: Failure?

    var body: some View {
        NavigationStack {
            List(periods.reversed()) { period in
                Button {
                    selection = period
                } label: {
                    PeriodLabel(
                        period: period,
                        part: period.duration / (periods.map(\.duration).max() ?? period.duration)
                    )
                }
            }
            .disabled(selection != nil)
            .overlay {
                if selection != nil {
                    ProgressView()
                } else if periods.isEmpty {
                    ContentUnavailableView(
                        "No recordings",
                        systemImage: "clock.arrow.circlepath",
                        description: Text("The app records the traffic while it is open.")
                    )
                }
            }
            .navigationTitle("Playback")
            .toolbar {
                Button("Delete all", systemImage: "trash", role: .destructive) { isConfirmingRemoval = true }
                    .disabled(periods.isEmpty)
                    .confirmationDialog(
                        "Delete all recordings?",
                        isPresented: $isConfirmingRemoval,
                        titleVisibility: .visible
                    ) {
                        Button("Delete", role: .destructive) { Task { await erase() } }
                    }
            }
            .alert(for: $failure)
        }
        .presentationDetents([.medium, .large])
        .task { await load() }
        // Closing the page cancels it.
        .task(id: selection) { if let selection { await play(selection) } }
    }

    private func load() async {
        do {
            periods = try await model.core.recorder.periods()
        } catch {
            failure = Failure("The recordings cannot be read.", error)
        }
    }

    private func play(_ period: RecordedPeriod) async {
        do {
            try await model.map.play(period.start...period.end)
            dismiss()
        } catch is CancellationError {
            // The user has closed the page.
        } catch {
            failure = Failure("The recording cannot be read.", error)
            selection = nil
        }
    }

    private func erase() async {
        do {
            try await model.core.eraseRecording()
        } catch {
            failure = Failure("The recordings could not be deleted.", error)
        }
        await load()
    }
}

/// A period with the colors that the sky had then. The longest one fills the row.
private struct PeriodLabel: View {
    let period: RecordedPeriod
    /// Of the longest period, from 0 to 1.
    let part: Double
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            HStack {
                Text(period.start..<period.end, format: .interval)
                Spacer()
                Text(Duration.seconds(period.duration), format: .units(allowed: [.hours, .minutes], width: .narrow))
                    .foregroundStyle(.secondary)
            }
            .monospacedDigit()
            GeometryReader { geometry in
                Capsule()
                    .fill(LinearGradient(colors: colors, startPoint: .leading, endPoint: .trailing))
                    .overlay { Capsule().strokeBorder(Color(.ink).opacity(0.25)) }
                    .frame(width: max(10, part * geometry.size.width))
            }
            .frame(height: 10)
            .accessibilityHidden(true)
        }
        .foregroundStyle(Color(.ink))
    }

    private var colors: [Color] {
        let light = model.dayLight(on: period.start)
        return light?.colors(from: period.start, to: period.end).map { Color(red: $0.x, green: $0.y, blue: $0.z) }
            ?? [Color(.dimmedInk)]
    }
}
