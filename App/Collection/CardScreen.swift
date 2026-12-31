import NearbyAircraftCore
import NearbyAircraftPresentation
import SwiftUI
import UIKit

/// The card of a type, which the user can share.
struct CardScreen: View {
    let type: ShortCode
    @Environment(AppModel.self) private var model
    @State private var photo: CardPhoto?
    @State private var picture: Image?
    @State private var isRemovingPhoto = false
    @State private var isRemovingSightings = false
    @State private var failure: Failure?

    var body: some View {
        NavigationStack {
            if let entry = model.collectionEntry(for: type) {
                CardView(entry, photo: photo, units: model.settings.units)
                    .padding()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                    .background(Color(.background))
                    .navigationTitle(entry.type.name)
                    .showsEntity(CardEntity.self, type.string)
                    .toolbar {
                        if let picture {
                            ShareLink(item: picture, preview: SharePreview(entry.type.name, image: picture))
                        }
                        if photo != nil {
                            Button("Remove the photo", systemImage: "trash", role: .destructive) {
                                isRemovingPhoto = true
                            }
                            .confirmationDialog(
                                "Remove the photo?",
                                isPresented: $isRemovingPhoto,
                                titleVisibility: .visible
                            ) {
                                Button("Remove", role: .destructive) { removePhoto() }
                            } message: {
                                Text("This deletes the small copy on the card.")
                            }
                        }
                        if entry.state == .seen {
                            Button("I have not seen it", systemImage: "eye.slash") { isRemovingSightings = true }
                                .confirmationDialog(
                                    "Mark this type as not seen?",
                                    isPresented: $isRemovingSightings,
                                    titleVisibility: .visible
                                ) {
                                    Button("Mark as not seen", role: .destructive) { removeSightings() }
                                } message: {
                                    Text("You keep the card, but lose the photo and the points for seeing it.")
                                }
                        }
                    }
                    .task(id: Contents(state: entry.state, photo: model.photoCaption(of: type))) {
                        await loadPhoto()
                        let card = CardView(entry, photo: photo, units: model.settings.units, isShared: true)
                        picture = Image(uiImage: card.picture)
                    }
                    .alert(for: $failure)
            }
        }
    }

    private struct Contents: Hashable {
        let state: CardFace.State
        let photo: PhotoAlbum.Caption?
    }

    private func loadPhoto() async {
        do {
            guard let caption = model.photoCaption(of: type),
                let image = try await model.core.photos.picture(of: type).flatMap(UIImage.init)
            else {
                photo = nil
                return
            }
            photo = CardPhoto(image: image, caption: caption)
        } catch {
            failure = Failure("The photo cannot be read.", error)
        }
    }

    private func removeSightings() {
        Task {
            do {
                try await model.removeSightings(of: type)
            } catch {
                failure = Failure("The sighting cannot be removed.", error)
            }
        }
    }

    private func removePhoto() {
        Task {
            do {
                try await model.core.photos.removePicture(of: type)
            } catch {
                failure = Failure("The photo cannot be removed.", error)
            }
        }
    }
}

/// What the user has gained by seeing an aircraft.
struct SightingScreen: View {
    let sighting: Sighting
    let senders: [String]
    @Environment(AppModel.self) private var model
    @State private var hasAppeared = false

    var body: some View {
        VStack(spacing: 24) {
            if let entry = sighting.type.flatMap(model.collectionEntry) {
                CardView(entry, units: model.settings.units)
            } else {
                ContentUnavailableView("The type of this aircraft is not known", systemImage: "questionmark")
            }
            VStack(spacing: 8) {
                if sighting.isNewType { Text("The first one that you have seen").font(.headline) }
                ForEach(sighting.targets) { target in
                    Label("Goal reached: \(target.name(model.settings.units))", systemImage: "checkmark")
                }
                ForEach(senders, id: \.self) { sender in
                    Label("\(sender) told you about it", systemImage: "person.2")
                }
                let points = sighting.points + senders.count * Handoff.points
                if points > 0 { Text("+^[\(points) point](inflect: true)") }
                if let collection = model.collection, collection.streak > 1 {
                    Text("Streak: \(collection.streak) days").foregroundStyle(.secondary)
                }
            }
        }
        .padding()
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(Color(.background))
        .sensoryFeedback(.success, trigger: hasAppeared)
        .onAppear { hasAppeared = true }
    }
}

/// Adds an aircraft that the user sees to the collection.
struct SightingButton: View {
    let address: AircraftAddress
    @Environment(AppModel.self) private var model

    var body: some View {
        Button("I see it", systemImage: "eye") { Task { await model.addSighting(of: address) } }
            .buttonStyle(.bordered)
    }
}
