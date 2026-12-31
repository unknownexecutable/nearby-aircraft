import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// The last photos, and which aircraft are on them.
struct PhotosScreen: View {
    @Environment(AppModel.self) private var model
    @Environment(\.dismiss) private var dismiss
    @State private var selection: SkyPhoto.ID?
    @State private var failure: Failure?

    var body: some View {
        NavigationStack {
            TabView(selection: $selection) {
                ForEach(photos) { photo in
                    PhotoPage(photo: photo, failure: $failure).tag(photo.id as SkyPhoto.ID?)
                }
            }
            .tabViewStyle(.page)
            .navigationTitle(title)
            .overlay {
                if photos.isEmpty {
                    ContentUnavailableView {
                        Label("No photos", systemImage: "photo")
                    } description: {
                        Text("Take one of an aircraft, and the app finds out which one it is.")
                    } actions: {
                        Button("Look up", systemImage: "viewfinder") {
                            // The sight can already be open below this page.
                            dismiss()
                            model.openSight()
                        }
                        .buttonStyle(.glass)
                    }
                }
            }
            .onChange(of: photos.last?.id, initial: true) { selection = photos.last?.id }
            .alert(for: $failure)
        }
    }

    private var photos: [SkyPhoto] { model.photos.photos }

    private var title: String {
        photos.first { $0.id == selection }?.aircraft?.track.typeName ?? String(localized: "Photo")
    }
}

private struct PhotoPage: View {
    let photo: SkyPhoto
    @Binding var failure: Failure?
    @Environment(AppModel.self) private var model
    @State private var isConfirmingDeletion = false

    var body: some View {
        List {
            Section {
                preview
            } footer: {
                Text(photo.date, format: .dateTime.weekday(.wide).day().month(.wide).hour().minute())
            }
            if let type = photo.sighting?.type { cardSection(type) }
            if photo.isDirectionKnown { aircraft }
            if let failure = photo.libraryFailure { librarySection(failure) }
        }
        .disabled(photo.isBeingStored)
        .animation(.snappy, value: photo.aircraft?.id)
        .sensoryFeedback(.selection, trigger: photo.aircraft?.id)
        .task { await model.photos.loadPreview(of: photo.id) }
    }

    @ViewBuilder
    private var preview: some View {
        switch photo.preview {
        case .notLoaded, .loading: ProgressView().frame(maxWidth: .infinity, minHeight: 200)
        case .loaded(let data):
            if let image = UIImage(data: data) {
                Image(uiImage: image).resizable().scaledToFit().listRowInsets(EdgeInsets())
                    .accessibilityLabel("Your photo")
            }
        case .unavailable: Label("The photo cannot be shown at the moment", systemImage: "photo")
        }
    }

    @ViewBuilder
    private var aircraft: some View {
        if let candidates = photo.candidates {
            if candidates.isEmpty {
                Text("The app does not know which aircraft was in this direction at that time.")
            } else {
                Section(photo.aircraft == nil ? "Which aircraft is it?" : "Is it another one?") {
                    ForEach(candidates) { candidate in
                        Button {
                            Task { await identify(candidate) }
                        } label: {
                            CandidateRow(candidate: candidate, isSelected: photo.aircraft?.id == candidate.id)
                        }
                    }
                    if photo.aircraft != nil { Button("None of these") { Task { await identify(nil) } } }
                }
            }
        } else {
            switch model.surroundings {
            case .locationDenied, .noConnection: SurroundingsPlaceholder(surroundings: model.surroundings)
            case .loading, .scene: LabeledContent("Looking for the aircraft") { ProgressView() }
            }
        }
    }

    private func librarySection(_ failure: SkyPhoto.LibraryFailure) -> some View {
        Section {
            if failure == .notAllowed { SettingsButton() }
            Button("Delete the photo", role: .destructive) { isConfirmingDeletion = true }
                .confirmationDialog(
                    "Delete the photo?",
                    isPresented: $isConfirmingDeletion,
                    titleVisibility: .visible
                ) {
                    Button("Delete", role: .destructive) { Task { await delete() } }
                } message: {
                    Text(model.isOnCard(photo) ? "Its card keeps a small copy." : "There is no other copy.")
                }
        } header: {
            Text("Not in your photo library")
        } footer: {
            VStack(alignment: .leading) {
                switch failure {
                case .notAllowed: Text("If you allow the app to add photos, it will be saved there.")
                case .failed:
                    Text("Maybe there is no space left. The app tries it again when you open it the next time.")
                }
                let count = model.photos.unsavedCount
                if count > 1 { Text("\(count) photos are only in this app.") }
            }
        }
    }

    private func cardSection(_ type: ShortCode) -> some View {
        Section {
            if model.isOnCard(photo) {
                Button("Show its card", systemImage: "square.grid.2x2") { model.page = .card(type) }
            } else if case .loaded = photo.preview {
                Button("Put it on the card", systemImage: "photo") { Task { await putOnCard() } }
            }
            if let points = photo.sighting?.points, points > 0 {
                Text("+^[\(points) point](inflect: true)")
                    .font(.system(.headline, design: .rounded))
                    .foregroundStyle(Color(.evening(0.1)))
            }
        }
    }

    private func identify(_ candidate: SkyPhoto.Candidate?) async {
        do {
            try await model.identify(candidate, on: photo.id)
        } catch {
            failure = Failure("The aircraft cannot be stored.", error)
        }
    }

    private func delete() async {
        do {
            try await model.photos.delete(photo.id)
        } catch {
            failure = Failure("The photo cannot be deleted.", error)
        }
    }

    private func putOnCard() async {
        do {
            try await model.putOnCard(photo.id)
        } catch {
            failure = Failure("The photo cannot be stored.", error)
        }
    }
}

private struct CandidateRow: View {
    let candidate: SkyPhoto.Candidate
    let isSelected: Bool
    @Environment(AppModel.self) private var model

    var body: some View {
        let distance = model.settings.units.text(distance: candidate.position.slantRange)
        LabeledContent {
            Image(systemName: isSelected ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(isSelected ? AnyShapeStyle(Color(.ink)) : AnyShapeStyle(.secondary))
                .contentTransition(.symbolEffect(.replace))
                .accessibilityHidden(true)
        } label: {
            HStack(spacing: 12) {
                AircraftSymbolView(track: candidate.track)
                VStack(alignment: .leading) {
                    Text(verbatim: candidate.track.typeName)
                    Text("\(candidate.track.name), \(distance)").font(.subheadline).foregroundStyle(.secondary)
                }
            }
        }
        .accessibilityAddTraits(isSelected ? .isSelected : [])
    }
}
