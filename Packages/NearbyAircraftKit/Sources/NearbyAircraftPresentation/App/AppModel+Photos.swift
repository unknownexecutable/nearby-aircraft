import Foundation
import NearbyAircraftCore

// What a photo changes in the collection, on the cards and for the friends.

extension AppModel {
    /// Takes a photo of the sky. If there is an aircraft in the middle of the sight, it is added to the collection.
    public func takePhoto() async {
        // People lock the device right after they have taken a photo.
        let endBackgroundTask = services.beginBackgroundTask("Store a photo")
        defer { endBackgroundTask() }
        guard let photo = await photos.takePhoto() else { return }
        async let identification: Void = identifyAimedAircraft(on: photo)
        await photos.saveOriginals()
        await identification
    }

    func receiveLockedPictures() async {
        await services.observeLockedPictures { picture in
            if try await photos.receive(picture) {
                // The user may already be looking at something else, for example at an aircraft in the sight.
                if page == nil, !isSightShown { page = .photos }
                await photos.findAircraft()
            }
            core.environment.startMainTask { await self.photos.saveOriginals() }
        }
    }

    // MARK: Aircraft

    private func identifyAimedAircraft(on id: SkyPhoto.ID) async {
        await photos.findAircraft()
        guard let photo = photos.photo(id), let candidate = photo.candidates?.first, candidate.id == photo.aimedAt
        else {
            return
        }
        do {
            try await identify(candidate, on: id)
        } catch {
            // The user can still choose the aircraft on the page of the photo.
            core.environment.logError("The aircraft on the photo cannot be stored: \(error)")
        }
    }

    /// Adds the aircraft on a photo to the collection. The first photo of a type goes on its card.
    ///
    /// - Parameter candidate: `nil` if it is none of them.
    public func identify(_ candidate: SkyPhoto.Candidate?, on id: SkyPhoto.ID) async throws {
        try await photos.withExclusiveAccess(to: id) { photo in
            guard photo.aircraft?.id != candidate?.id else { return }
            await core.photos.load()
            if let aircraft = photo.aircraft, let sighting = photo.sighting {
                // It was another one.
                if let type = sighting.type, core.photos.captions.value?[type]?.belongs(to: photo) == true {
                    try await core.photos.removePicture(of: type)
                }
                try await core.removeSighting(aircraft.observation.contact)
                if latestSighting?.aircraft == aircraft.id { latestSighting = nil }
                photos.change(id) { ($0.aircraft, $0.sighting) = (nil, nil) }
            }
            guard let candidate else { return friends.startSynchronization() }
            let sighting = try await core.addSighting(of: candidate.track, candidate.observation.contact)
            photos.change(id) { ($0.aircraft, $0.sighting) = (candidate, sighting) }
            await didSee(candidate.id, sighting)
            if let type = sighting.type, let captions = core.photos.captions.value, captions[type] == nil {
                try await put(photo, of: candidate.track, on: type)
            }
        }
    }

    /// Lets the user choose again which aircraft is on the photos of a type that they have not seen.
    func forgetAircraft(of type: ShortCode) {
        for photo in photos.photos where photo.sighting?.type == type {
            photos.change(photo.id) { ($0.aircraft, $0.sighting) = (nil, nil) }
        }
    }

    // MARK: Cards

    /// Puts a photo on the card of its type. It takes the place of an earlier one.
    public func putOnCard(_ id: SkyPhoto.ID) async throws {
        try await photos.withExclusiveAccess(to: id) { photo in
            guard let aircraft = photo.aircraft?.track, let type = photo.sighting?.type else { return }
            try await put(photo, of: aircraft, on: type)
        }
    }

    private func put(_ photo: SkyPhoto, of aircraft: Track, on type: ShortCode) async throws {
        guard case .loaded(let preview) = photo.preview else { return }
        let caption = PhotoAlbum.Caption(
            date: photo.date,
            aircraft: aircraft.registration.isEmpty ? aircraft.name : aircraft.registration.string
        )
        try await core.photos.setPicture(preview, caption, of: type)
    }

    /// What is known about the photo on a card, or `nil` if there is none.
    public func photoCaption(of type: ShortCode) -> PhotoAlbum.Caption? { photoCaptions.value?[type] }

    /// Whether a photo is the one on the card of its type.
    public func isOnCard(_ photo: SkyPhoto) -> Bool {
        photo.sighting?.type.flatMap(photoCaption)?.belongs(to: photo) ?? false
    }
}

extension PhotoAlbum.Caption {
    /// The database rounds the date.
    fileprivate func belongs(to photo: SkyPhoto) -> Bool { abs(date.timeIntervalSince(photo.date)) < 0.01 }
}
