import Foundation
import NearbyAircraftCapture
import NearbyAircraftCore
import Observation

/// The photos of the sky, what can be on them, and how their files get into the photo library of the user.
@MainActor @Observable
public final class PhotosModel {
    /// Those that the user has taken since the launch, also on the Lock Screen, and earlier ones that are only in the app. The latest
    /// one is last.
    public private(set) var photos: [SkyPhoto] = []
    /// The number of photos that are only in the app, also if there are too many for ``photos``.
    public private(set) var unsavedCount = 0
    public private(set) var isTakingPhoto = false
    public var failure: PhotoFailure?

    @ObservationIgnored private let core: AircraftCore
    @ObservationIgnored private let services: any DeviceServices
    @ObservationIgnored private let sight: SightModel
    /// The number of all photos since the launch.
    @ObservationIgnored private var photoCount = 0
    /// The file of the last photo that the user has taken in the sight, until they know that the library has not accepted it.
    @ObservationIgnored private var latestOriginal: PictureName?
    @ObservationIgnored private var isSavingOriginals = false
    @ObservationIgnored private var isSavingDue = false
    /// What the library has not accepted since the user has opened the app.
    @ObservationIgnored private var refusedOriginals: Set<PictureName> = []
    /// The last one of those that make the previews of pictures from the Lock Screen.
    @ObservationIgnored private var previewTask: Task<Void, Never>?

    /// A preview has some hundred kilobytes.
    private static let maximumPhotoCount = 20

    init(core: AircraftCore, services: any DeviceServices, sight: SightModel) {
        self.core = core
        self.services = services
        self.sight = sight
    }

    private var clock: CoreClock { core.environment.clock }

    // MARK: Taking photos

    /// Takes a photo and stores it. Returns `nil` if that is not possible.
    func takePhoto() async -> SkyPhoto.ID? {
        guard !isTakingPhoto, sight.isCameraOn else { return nil }
        let (date, direction, aimedAt) = (clock.date, sight.photoDirection, sight.aimedAt)
        guard let picture = await takePicture() else { return nil }
        let name = PictureName(takenAt: date)
        latestOriginal = name
        let photo = addPhoto(name, direction, aimedAt: aimedAt, preview: .loading)
        // Before anything else, so that nothing that happens later can lose it.
        await store(picture, name, of: photo)
        await makePreview(of: photo) { picture }
        return photo
    }

    private func takePicture() async -> Data? {
        isTakingPhoto = true
        // The next one does not have to wait until this one is stored.
        defer { isTakingPhoto = false }
        do {
            return try await services.takePicture()
        } catch {
            failure = .notTaken
            core.environment.logError("The photo has failed: \(error)")
            return nil
        }
    }

    private func store(_ picture: Data, _ name: PictureName, of photo: SkyPhoto.ID) async {
        do {
            try await core.pictures.add(picture, name)
        } catch {
            failure = .notStored
            change(photo) { $0.original = nil }
            core.environment.logError("The photo cannot be stored: \(error)")
        }
    }

    /// Adds a picture that the user has taken while the device was locked.
    ///
    /// - Returns: Whether they have taken it just now. Later, they have opened the app for something else.
    func receive(_ picture: LockedPicture) async throws -> Bool {
        let data = try await picture.data()
        let isInLibrary = picture.details?.isInPhotoLibrary ?? false
        let isNew = clock.date.timeIntervalSince(picture.name.date) < 3600
        let direction = picture.details.flatMap(PhotoDirection.init)
        let photo = isNew ? addPhoto(picture.name, direction, isInLibrary: isInLibrary, preview: .loading) : nil
        do {
            // Before anything else, because the device deletes the file afterwards.
            if !isInLibrary { try await core.pictures.add(data, picture.name) }
        } catch {
            // It comes again.
            photos.removeAll { $0.id == photo }
            failure = .notStored
            throw error
        }
        if let photo {
            // The next picture does not have to wait for the preview. But each preview needs a lot of memory.
            let previousTask = previewTask
            previewTask = core.environment.startMainTask {
                await previousTask?.value
                await self.makePreview(of: photo) { data }
            }
        }
        return isNew
    }

    // MARK: List

    func photo(_ id: SkyPhoto.ID) -> SkyPhoto? { photos.first { $0.id == id } }

    func change(_ id: SkyPhoto.ID, _ change: (inout SkyPhoto) -> Void) {
        // The user can have taken many others in the meantime.
        if let index = photos.firstIndex(where: { $0.id == id }) { change(&photos[index]) }
    }

    /// Runs something that stores what is on a photo. What the user taps in the meantime does not count.
    func withExclusiveAccess(to id: SkyPhoto.ID, _ body: (SkyPhoto) async throws -> Void) async throws {
        guard let photo = photo(id), !photo.isBeingStored else { return }
        change(id) { $0.isBeingStored = true }
        defer { change(id) { $0.isBeingStored = false } }
        try await body(photo)
    }

    /// Has to be called before the file is stored. Otherwise, ``saveOriginals()`` could find it in the meantime and add the photo,
    /// too.
    private func addPhoto(
        _ name: PictureName,
        _ direction: PhotoDirection?,
        aimedAt: AircraftAddress? = nil,
        isInLibrary: Bool = false,
        preview: SkyPhoto.Preview = .notLoaded
    ) -> SkyPhoto.ID {
        // A picture from the Lock Screen comes again if the app has ended too early, and may already be here without its direction.
        photos.removeAll { $0.original == name }
        photoCount += 1
        photos.append(
            SkyPhoto(
                id: photoCount,
                date: name.date,
                direction: direction,
                aimedAt: aimedAt,
                original: isInLibrary ? nil : name,
                preview: preview
            )
        )
        // Those of an earlier launch can come later.
        photos.sort { ($0.date, $0.id) < ($1.date, $1.id) }
        if photos.count > Self.maximumPhotoCount { photos.removeFirst() }
        return photoCount
    }

    /// Deletes a photo that is only in the app.
    public func delete(_ id: SkyPhoto.ID) async throws {
        guard let original = photo(id)?.original else { return }
        try await core.pictures.remove(original)
        photos.removeAll { $0.id == id }
        // This also brings older ones, for which there was no place in the list.
        await saveOriginals()
    }

    // MARK: Previews

    private func makePreview(of photo: SkyPhoto.ID, _ picture: () async throws -> Data) async {
        change(photo) { $0.preview = .loading }
        do {
            let preview = try await services.makePreview(of: try await picture())
            change(photo) { $0.preview = .loaded(preview) }
        } catch {
            core.environment.logError("The photo cannot be shown: \(error)")
            change(photo) { $0.preview = .unavailable }
            removeIfEmpty(photo)
        }
    }

    /// Has to be called when a photo appears on the screen.
    public func loadPreview(of id: SkyPhoto.ID) async {
        guard let photo = photo(id), [.notLoaded, .unavailable].contains(photo.preview), let original = photo.original
        else { return }
        await makePreview(of: id) { try await core.pictures.data(of: original) }
    }

    // MARK: Photo library

    /// Tries again what the library has refused before the user has opened the app this time.
    func retryOriginals() async {
        refusedOriginals = []
        await saveOriginals()
    }

    /// Moves the originals to the photo library of the user. What it does not accept stays in the app, which tries it again when the
    /// user opens it the next time.
    func saveOriginals() async {
        isSavingDue = true
        // The one that is running does it again.
        guard !isSavingOriginals else { return }
        isSavingOriginals = true
        defer { isSavingOriginals = false }
        while isSavingDue {
            isSavingDue = false
            do {
                try await moveOriginals()
            } catch {
                core.environment.logError("The photos cannot be read: \(error)")
            }
        }
    }

    private func moveOriginals() async throws {
        guard try await !core.pictures.pictures().isEmpty else {
            unsavedCount = 0
            return
        }
        guard await services.requestPhotoLibraryPermission() else { return try await showOriginals(.notAllowed) }
        while let original = try await core.pictures.pictures().first(where: { !refusedOriginals.contains($0) }) {
            if await save(original) { continue }
            refusedOriginals.insert(original)
            // About all others, the page of the photos says it.
            if original == latestOriginal { (failure, latestOriginal) = (.notInLibrary, nil) }
        }
        try await showOriginals(.failed)
    }

    /// Returns whether the library has accepted the photo.
    private func save(_ original: PictureName) async -> Bool {
        do {
            try await services.addToPhotoLibrary(try await core.pictures.data(of: original))
            try await core.pictures.remove(original)
        } catch {
            core.environment.logError("A photo cannot be saved: \(error)")
            return false
        }
        if let photo = photos.first(where: { $0.original == original }) {
            change(photo.id) { ($0.original, $0.libraryFailure) = (nil, nil) }
            removeIfEmpty(photo.id)
        }
        return true
    }

    /// The library can accept a photo of an earlier launch before anybody has looked at it. Then the app does not have its file any
    /// more, and does not know what is on it.
    private func removeIfEmpty(_ id: SkyPhoto.ID) {
        photos.removeAll { photo in
            photo.id == id && photo.original == nil && !photo.isDirectionKnown
                && [.notLoaded, .unavailable].contains(photo.preview)
        }
    }

    /// Shows which photos are only in the app, also those of earlier launches.
    private func showOriginals(_ failure: SkyPhoto.LibraryFailure) async throws {
        let originals = try await core.pictures.pictures()
        unsavedCount = originals.count
        for original in originals.suffix(Self.maximumPhotoCount) {
            if let photo = photos.first(where: { $0.original == original }) {
                change(photo.id) { $0.libraryFailure = failure }
            } else if try await core.pictures.pictures().contains(original) {
                // If the user has deleted it in the meantime, it is not there any more.
                change(addPhoto(original, nil)) { $0.libraryFailure = failure }
            }
        }
    }

    // MARK: Aircraft

    /// Right after the launch, the first scan takes a moment.
    func keepIdentified() async { for await _ in core.scene.values { await findAircraft() } }

    /// Finds out what can be on the photos. The receiver of the user is faster than the servers, but does not find everything, so
    /// the app looks again as soon as they have responded.
    func findAircraft() async {
        guard let scene = core.ownScene else { return }
        let coverage = core.surroundingsCoverage.value
        for photo in photos where photo.aircraft == nil && ![coverage, .complete].contains(photo.coverage) {
            guard let direction = photo.direction,
                let observations = await core.observations(at: clock.timestamp(of: photo.date))
            else { continue }
            let aircraft = direction.candidates(
                among: observations,
                aimedAt: photo.aimedAt,
                variation: scene.magneticVariation ?? 0
            )
            change(photo.id) { ($0.candidates, $0.coverage) = (aircraft.map(SkyPhoto.Candidate.init), coverage) }
        }
    }
}
