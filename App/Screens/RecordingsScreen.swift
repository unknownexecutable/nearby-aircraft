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
                    Text(period.start..<period.end, format: .interval)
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
