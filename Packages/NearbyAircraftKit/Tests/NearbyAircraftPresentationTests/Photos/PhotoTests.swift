import Foundation
import NearbyAircraftCapture
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Photos", .onSimulatedPhone)
struct PhotoTests {
    /// Two aircraft that circle, one in the north and one in the east. Both are about 20 degrees above the horizon.
    private let phone: SimulatedPhone
    private let north = AircraftAddress(rawValue: 0xA00001)
    private let east = AircraftAddress(rawValue: 0xA00002)

    init() throws {
        func aircraft(_ address: UInt32, _ type: ShortCode, at position: LocalPoint) -> SimulatedAircraft {
            SimulatedAircraft(
                address: AircraftAddress(rawValue: address),
                callsign: ShortCode("UAL\(address % 100)"),
                type: type,
                start: LocalProjection(center: .sanFrancisco).coordinate(of: position),
                heading: 0,
                groundSpeed: 60,
                altitude: 11_000,
                turnRate: 6
            )
        }
        phone = try SimulatedPhone(
            sky: SimulatedSky(
                aircraft: [
                    aircraft(0xA00001, "B744", at: LocalPoint(x: 0, y: 5)),
                    aircraft(0xA00002, "B738", at: LocalPoint(x: 5, y: 0)),
                ]
            )
        )
    }

    /// Opens the sight and runs `body` when there is traffic.
    private func withSight(_ body: @escaping @MainActor @Sendable (AppModel) async throws -> Void) throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            phone.app.openSight()
            try await phone.wait(1)
            try await body(phone.app)
            try await phone.expectOrderlyExit()
            #expect(phone.cameraUseCount == 0)
        }
    }

    @Test("of the aircraft in the middle go on the card of its type")
    func identifiesAimedAircraft() throws {
        try withSight { [phone, north] app in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            await app.takePhoto()
            let photo = try #require(app.photos.photos.first)
            #expect(photo.aircraft?.id == north)
            #expect(photo.sighting?.isNewType == true)
            #expect(photo.candidates?.map(\.id) == [north])
            #expect(!app.photos.isTakingPhoto)
            #expect(phone.photoLibrary == [Data("original 1".utf8)])

            try await phone.wait(1)
            #expect(app.isOnCard(photo))
            #expect(app.collectionEntry(for: "B744")?.state == .seen)
            #expect(app.photoCaption(of: "B744")?.aircraft == "UAL61")
            #expect(try await app.core.photos.picture(of: "B744") == Data("small original 1".utf8))
            #expect(phone.device.errors.value == [])
        }
    }

    @Test("do not replace the one on the card before the user says so")
    func keepsFirstPhoto() throws {
        try withSight { [phone] app in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            await app.takePhoto()
            try await phone.wait(60)
            await app.takePhoto()
            try await phone.wait(1)
            #expect(app.photos.photos.count == 2)
            let (first, second) = (try #require(app.photos.photos.first), try #require(app.photos.photos.last))
            #expect(second.aircraft != nil)
            #expect(app.isOnCard(first) && !app.isOnCard(second))

            try await app.putOnCard(second.id)
            try await phone.wait(1)
            #expect(app.isOnCard(second) && !app.isOnCard(first))

            try await app.core.photos.removePicture(of: "B744")
            try await phone.wait(1)
            #expect(app.photoCaption(of: "B744") == nil)
            #expect(!app.isOnCard(second))
        }
    }

    @Test("ask for the aircraft if there is none in the middle")
    func asksForAircraft() throws {
        try withSight { [phone, east] app in
            // The compass is wrong by 15 degrees.
            phone.heldAttitude = DeviceAttitude(azimuth: 105, elevation: 20)
            try await phone.wait(1)
            await app.takePhoto()
            let first = try #require(app.photos.photos.first)
            let candidate = try #require(first.candidates?.first)
            #expect(candidate.id == east)
            #expect(first.aircraft == nil)

            phone.heldAttitude = DeviceAttitude(azimuth: 230, elevation: 20)
            try await phone.wait(1)
            await app.takePhoto()
            #expect(app.photos.photos.last?.candidates?.isEmpty == true)
            #expect(phone.photoLibrary.count == 2)

            // The user only says it now.
            try await app.identify(candidate, on: first.id)
            try await phone.wait(1)
            #expect(app.isOnCard(first) == false)
            #expect(app.isOnCard(try #require(app.photos.photos.first)))
        }
    }

    @Test("can be corrected, and then nothing of the wrong aircraft remains")
    func correctsAircraft() throws {
        try withSight { [phone, north, east] app in
            // Between both of them, but closer to the one in the north.
            phone.heldAttitude = DeviceAttitude(azimuth: 44, elevation: 20)
            phone.zoomedFieldOfView = 60
            try await phone.wait(1)
            await app.takePhoto()
            let photo = try #require(app.photos.photos.first)
            let candidates = try #require(photo.candidates)
            #expect(Set(candidates.map(\.id)) == [north, east])
            let points = try #require(app.collection).points
            let wrong = try #require(candidates.first { $0.id == north })
            let right = try #require(candidates.first { $0.id == east })
            try await app.identify(wrong, on: photo.id)
            try await phone.wait(1)
            #expect(app.collectionEntry(for: "B744")?.state == .seen)
            #expect(app.photoCaption(of: "B744") != nil)
            let reachedTargets = app.dailyTargets.value.filter { $0.solution != nil }

            try await app.identify(right, on: photo.id)
            try await phone.wait(1)
            let correctedPhoto = try #require(app.photos.photos.first)
            #expect(correctedPhoto.aircraft?.id == east)
            #expect(app.isOnCard(correctedPhoto))
            #expect(app.collectionEntry(for: "B744")?.state == .onRadar)
            #expect(app.collectionEntry(for: "B738")?.state == .seen)
            #expect(app.photoCaption(of: "B744") == nil)
            #expect(app.photoCaption(of: "B738") != nil)
            #expect(app.dailyTargets.value.allSatisfy { $0.solution == nil || $0.solution == "UAL62" })
            #expect(!reachedTargets.isEmpty)
            #expect(try #require(app.collection).points == points + (try #require(correctedPhoto.sighting)).points)
        }
    }

    @Test("can show none of the aircraft that the app knows, and then nothing remains")
    func removesAircraft() throws {
        try withSight { [phone] app in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            let points = try #require(app.collection).points
            await app.takePhoto()
            let photo = try #require(app.photos.photos.first)
            #expect(photo.aircraft != nil)
            try await phone.wait(1)
            #expect(try #require(app.collection).streak == 1)

            try await app.identify(nil, on: photo.id)
            try await phone.wait(1)
            #expect(app.photos.photos.first?.aircraft == nil)
            #expect(app.photos.photos.first?.sighting == nil)
            #expect(app.photoCaption(of: "B744") == nil)
            #expect(app.collectionEntry(for: "B744")?.state == .onRadar)
            #expect(try #require(app.collection).streak == 0)
            #expect(try #require(app.collection).points == points)
            #expect(app.dailyTargets.value.allSatisfy { $0.solution == nil })
        }
    }

    @Test("are also taken when it is not known how the user holds the phone")
    func worksWithoutCompass() throws {
        try withSight { [phone] app in
            await app.takePhoto()
            #expect(app.photos.photos.first?.isDirectionKnown == false)
            #expect(phone.photoLibrary.count == 1)
        }
    }

    @Test("are complete even if the user locks the phone right after they have taken one")
    func finishesInBackground() throws {
        try withSight { [phone, north] app in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            let task = phone.startTask { await app.takePhoto() }
            try await phone.wait(0.1)
            phone.leaveApp()
            #expect(phone.backgroundTaskCount == 2)
            await task.value
            #expect(app.photos.photos.first?.aircraft?.id == north)
            #expect(phone.photoLibrary.count == 1)
            try await phone.wait(5)
            #expect(phone.backgroundTaskCount == 0)
            phone.openApp()
        }
    }

    @Test("that have failed do not get lost silently")
    func reportsFailure() throws {
        try withSight { [phone] app in
            phone.isCameraBroken = true
            await app.takePhoto()
            #expect(app.photos.failure == .notTaken)
            #expect(app.photos.photos.isEmpty)

            #expect(phone.device.errors.value.count == 1)
        }
    }

    @Test("get into the library even if the phone cannot show them, also those from the Lock Screen")
    func survivesMissingPreview() throws {
        try withSight { [phone, north] app in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            phone.isMemoryFull = true
            try await phone.wait(1)
            await app.takePhoto()
            #expect(phone.photoLibrary == [Data("original 1".utf8)])
            #expect(app.photos.failure == nil)
            let photo = try #require(app.photos.photos.first)
            #expect(photo.preview == .unavailable)
            #expect(photo.aircraft?.id == north)
            #expect(!app.isOnCard(photo))

            try phone.takeLockedPicture()
            try await phone.wait(5)
            #expect(phone.photoLibrary == [Data("original 1".utf8), Data("locked".utf8)])
            #expect(app.photos.photos.last?.candidates?.map(\.id) == [north])
        }
    }

    @Test("tell the user if the app cannot store them, for example because there is no space left")
    func reportsMissingSpace() throws {
        try withSight { [phone, north] app in
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            // Nothing can be stored in a folder that is a file.
            try Data().write(to: phone.device.folder.url.appending(path: "Pictures"))
            await app.takePhoto()
            #expect(app.photos.failure == .notStored)
            // The user can still see it, and what is on it.
            let photo = try #require(app.photos.photos.first)
            #expect(photo.candidates?.map(\.id) == [north])
            #expect(photo.original == nil)
            #expect(phone.photoLibrary.isEmpty)
            #expect(phone.device.errors.value.contains { $0.hasPrefix("The photo cannot be stored") })
        }
    }

    // MARK: Photo library

    @Test("do not wait for the answer to the question for the photo library, and nothing gets lost in the meantime")
    func keepsOriginals() throws {
        try phone.run { [phone] in phone.allowsPhotoLibrary = nil }
        try phone.run { [phone, north] in
            phone.openApp()
            try await phone.wait(10)
            phone.app.openSight()
            phone.heldAttitude = DeviceAttitude(azimuth: 0, elevation: 20)
            try await phone.wait(1)
            for count in 1...2 {
                phone.startTask { await phone.app.takePhoto() }
                try await phone.wait(1)
                #expect(!phone.app.photos.isTakingPhoto)
                #expect(phone.app.photos.photos.count == count)
                #expect(phone.app.photos.photos.last?.aircraft?.id == north)
                #expect(phone.app.photos.photos.last?.libraryFailure == nil)
            }
            #expect(phone.photoLibrary.isEmpty)
        }
        try phone.killApp()
        try phone.run { [phone] in
            phone.allowsPhotoLibrary = true
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.photoLibrary == [Data("original 1".utf8), Data("original 2".utf8)])
            #expect(try await phone.app.core.pictures.pictures().isEmpty)
            #expect(phone.app.photos.photos.isEmpty)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("stay in the app if the photo library does not accept them", arguments: [true, false])
    func keepsRefusedPhotos(isAllowed: Bool) throws {
        try withSight { [phone] app in
            (phone.allowsPhotoLibrary, phone.isPhotoLibraryFull) = (isAllowed, isAllowed)
            await app.takePhoto()
            #expect(app.photos.failure == (isAllowed ? .notInLibrary : nil))
            #expect(app.photos.photos.first?.libraryFailure == (isAllowed ? .failed : .notAllowed))
            #expect(phone.device.errors.value.count == (isAllowed ? 1 : 0))
            // Once is enough.
            app.photos.failure = nil
            try await phone.expectOrderlyExit()
            phone.openApp()
            try await phone.wait(5)
            #expect(app.photos.failure == nil)
        }
        try phone.killApp()
        try phone.run { [phone] in
            phone.isPhotoLibraryFull = false
            phone.allowsPhotoLibrary = false
            phone.openApp()
            try await phone.wait(1)
            let photo = try #require(phone.app.photos.photos.first)
            #expect(photo.libraryFailure == .notAllowed)
            #expect(!photo.isDirectionKnown)
            #expect(phone.app.photos.unsavedCount == 1)
            try await phone.expectOrderlyExit()

            // The user has changed their mind.
            phone.allowsPhotoLibrary = true
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.photoLibrary.count == 1)
            #expect(phone.app.photos.unsavedCount == 0)
            // Nobody has looked at the photo before, and now its file is gone.
            #expect(phone.app.photos.photos.isEmpty)
        }
    }

    @Test(
        "of earlier launches are visible or not in the list any more after the library has accepted them",
        arguments: [0, 0.05, 2] as [Seconds]
    )
    func keepsVisiblePhotos(delay: Seconds) throws {
        try phone.run { [phone] in
            phone.allowsPhotoLibrary = false
            try phone.takeLockedPicture(secondsAgo: 7200)
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.app.photos.photos.map(\.preview) == [.notLoaded])
            phone.leaveApp()
            try await phone.wait(5)
            phone.allowsPhotoLibrary = true
            phone.show(.photos)
            phone.openApp()
            phone.startTask { await phone.app.photos.loadPreview(of: 1) }
            try await phone.wait(delay)
            await phone.app.photos.saveOriginals()
            try await phone.wait(2)
            #expect(phone.photoLibrary.count == 1)
            // Either the user sees it, or it is not in the list any more.
            #expect(phone.app.photos.photos.allSatisfy { $0.preview == .loaded(Data("small locked".utf8)) })
        }
    }

    @Test("are saved even if the photo library never accepts an earlier one")
    func skipsDamagedPhoto() throws {
        try phone.run { [phone] in
            try phone.takeLockedPicture("damaged", secondsAgo: 120)
            try phone.takeLockedPicture("new", secondsAgo: 60)
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.photoLibrary == [Data("new".utf8)])
            #expect(phone.app.photos.photos.map(\.libraryFailure) == [.failed, nil])
            // The user is not in the sight, and the page says it.
            #expect(phone.app.photos.failure == nil)
            #expect(phone.device.errors.value.count == 1)
        }
    }

    @Test("of earlier launches are only read when the user looks at them, and all of them can be deleted")
    func showsOldPhotos() throws {
        try phone.run { [phone] in
            phone.allowsPhotoLibrary = false
            for age in 1...22 {
                let name = PictureName(takenAt: phone.date - Double(age) * 86_400)
                try await phone.app.core.pictures.add(Data("\(age)".utf8), name)
            }
            phone.openApp()
            try await phone.wait(5)
            let photos = phone.app.photos
            #expect(photos.photos.count == 20)
            #expect(photos.unsavedCount == 22)
            #expect(phone.previewCount == 0)
            #expect(photos.photos.allSatisfy { $0.preview == .notLoaded })
            phone.show(.photos)
            try await phone.wait(5)
            #expect(phone.previewCount == 20)
            #expect(photos.photos.last?.preview == .loaded(Data("small 1".utf8)))

            for _ in 0..<20 { try await photos.delete(try #require(photos.photos.last).id) }
            #expect(photos.photos.count == 2)
            #expect(photos.unsavedCount == 2)
            for photo in photos.photos { try await photos.delete(photo.id) }
            #expect(photos.photos.isEmpty)
            #expect(photos.unsavedCount == 0)
            #expect(phone.device.errors.value == [])
        }
    }

    @Test("can be deleted as long as they are only in the app")
    func deletesPhoto() throws {
        try withSight { [phone] app in
            phone.allowsPhotoLibrary = false
            await app.takePhoto()
            try await app.photos.delete(try #require(app.photos.photos.first).id)
            #expect(app.photos.photos.isEmpty)
            #expect(try await app.core.pictures.pictures().isEmpty)
        }
    }

    // MARK: Lock Screen

    @Test("from the Lock Screen are saved, no matter how old they are and whether the library accepts them")
    func savesLockedPictures() throws {
        try phone.run { [phone] in
            try phone.takeLockedPicture("old", secondsAgo: 7200)
            try phone.takeLockedPicture("new", secondsAgo: 60)
            phone.allowsPhotoLibrary = false
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.page == .photos)
            #expect(phone.app.photos.photos.map(\.libraryFailure) == [.notAllowed, .notAllowed])
            #expect(phone.lockedFolders.isEmpty)
            try await phone.expectOrderlyExit()

            phone.allowsPhotoLibrary = true
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.photoLibrary == [Data("old".utf8), Data("new".utf8)])
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("from the Lock Screen appear all at once, even if it takes long to read them")
    func receivesSeveralPictures() throws {
        try phone.run { [phone] in
            phone.previewDuration = 2
            for (contents, age) in [("first", 30), ("second", 20), ("third", 10)] as [(String, Seconds)] {
                try phone.takeLockedPicture(contents, secondsAgo: age)
            }
            phone.openApp()
            try await phone.wait(1)
            #expect(phone.app.page == .photos)
            #expect(phone.app.photos.photos.map(\.preview) == [.loading, .loading, .loading])
            #expect(phone.lockedFolders.isEmpty)
            // The page does not come back.
            phone.show(nil)
            try await phone.wait(10)
            #expect(phone.app.page == nil)
            let previews = ["first", "second", "third"].map { SkyPhoto.Preview.loaded(Data("small \($0)".utf8)) }
            #expect(phone.app.photos.photos.map(\.preview) == previews)
            #expect(phone.previewCount == 3)
            #expect(phone.photoLibrary.count == 3)
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("from the Lock Screen that are already in the photo library are not added again")
    func receivesSavedPicture() throws {
        try phone.run { [phone, north] in
            try phone.takeLockedPicture(isInLibrary: true)
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.page == .photos)
            let photo = try #require(phone.app.photos.photos.first)
            #expect(photo.candidates?.map(\.id) == [north])
            #expect(photo.preview == .loaded(Data("small locked".utf8)))
            #expect(photo.libraryFailure == nil)
            #expect(phone.photoLibrary == [Data("locked".utf8)])
        }
        #expect(phone.device.errors.value == [])
    }

    @Test("from the Lock Screen do not take the place of what the user has just opened")
    func doesNotInterrupt() throws {
        try phone.run { [phone] in
            try phone.takeLockedPicture()
            phone.app.open(.sight(nil))
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.photos.photos.count == 1)
            #expect(phone.app.isSightShown)
            // The user has tapped the button of the camera on the Lock Screen.
            phone.app.open(.photos)
            #expect(phone.app.page == .photos && !phone.app.isSightShown)
        }
    }

    @Test("from the Lock Screen are saved even if nothing else is known about them")
    func receivesPictureWithoutDetails() throws {
        try phone.run { [phone] in
            try phone.takeLockedPicture()
            let files = try phone.lockedFolders.flatMap {
                try FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil)
            }
            for file in files where file.pathExtension == "json" { try FileManager.default.removeItem(at: file) }
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.photoLibrary == [Data("locked".utf8)])
            #expect(phone.app.photos.photos.map(\.isDirectionKnown) == [false])
        }
    }

    @Test("from the Lock Screen that the app cannot store come again, and the user reads why")
    func keepsPicturesWithoutSpace() throws {
        try phone.run { [phone] in
            // Nothing can be stored in a folder that is a file.
            let folder = phone.device.folder.url.appending(path: "Pictures")
            try Data().write(to: folder)
            try phone.takeLockedPicture()
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.photos.photos.isEmpty)
            #expect(phone.app.photos.failure == .notStored)
            #expect(phone.app.page == nil)
            try FileManager.default.removeItem(at: folder)
            phone.leaveApp()
            try await phone.wait(5)
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.photos.photos.count == 1)
            #expect(phone.photoLibrary == [Data("locked".utf8)])
            #expect(phone.lockedFolders.isEmpty)
        }
    }

    @Test("from the Lock Screen are identified after the call in which the app shows the sky above a friend")
    func waitsForEndOfCall() throws {
        try phone.run { [phone, north] in
            phone.openApp()
            try await phone.wait(30)
            let area = CoverageArea(center: Coordinate(clampingLatitude: 33.94, longitude: -118.41), radius: 50)
            let scope = SharedScope(area: area, range: 10, author: UUID())
            phone.onScopeCall(
                ScopeCall(scope, isHost: false) { _ in
                } onLeave: {
                }
            )
            try await phone.wait(5)
            try phone.takeLockedPicture()
            try await phone.wait(20)
            #expect(phone.app.photos.photos.count == 1)
            #expect(phone.app.photos.photos.first?.candidates == nil)
            phone.onScopeCall(nil)
            try await phone.wait(20)
            #expect(phone.app.photos.photos.first?.candidates?.map(\.id) == [north])
        }
    }

    @Test("from the Lock Screen show what the receiver of the user finds, and everything as soon as a server responds")
    func looksAgain() throws {
        phone.device.network.unreceivedAircraft[.receiver] = [north]
        phone.device.setPositionServers(.unreachable)
        try phone.run { [phone, north, east] in
            phone.app.settings.core.receiverAddress = "raspberrypi.local"
            // Between the two aircraft, which are both on it.
            try phone.takeLockedPicture(details: LockedPicture.Details(azimuth: 45, elevation: 20, fieldOfView: 60))
            phone.openApp()
            try await phone.wait(5)
            #expect(phone.app.photos.photos.first?.candidates?.map(\.id) == [east])
            phone.device.setPositionServers(.normal)
            try await phone.wait(60)
            #expect(Set(try #require(phone.app.photos.photos.first?.candidates).map(\.id)) == [north, east])
        }
    }

    @Test("from the Lock Screen are not turned by the magnetic north of another region on the map")
    func usesMagneticNorthOfUser() throws {
        let newYork = Coordinate(clampingLatitude: 40.7, longitude: -74)
        // With the north of New York, this one would be in the middle of the photo.
        let position = LocalPoint(x: -5 * sin(25 * radiansPerDegree), y: 5 * cos(25 * radiansPerDegree))
        var other = try #require(phone.device.network.sky.aircraft.first)
        (other.address, other.start) = (.test, LocalProjection(center: .sanFrancisco).coordinate(of: position))
        phone.device.network.sky.aircraft +=
            [other] + .airliners(magneticVariation: 13) + .airliners(20, around: newYork, magneticVariation: -12)
        try phone.run { [phone, north] in
            let app = phone.app
            app.showMap()
            phone.openApp()
            app.map.show(newYork, isAnimated: false)
            try await phone.wait(20)
            #expect(app.core.tracks.value.tracks.values.magneticVariation == -12)
            try phone.takeLockedPicture(details: LockedPicture.Details(azimuth: 347, elevation: 20, fieldOfView: 30))
            try await phone.wait(5)
            #expect(app.photos.photos.first?.candidates?.first?.id == north)
        }
    }

    @Test("from the Lock Screen show which aircraft was there")
    func identifiesLockedPicture() throws {
        try phone.run { [phone, north] in
            try await phone.wait(30)
            try phone.takeLockedPicture("first", secondsAgo: 60)
            try phone.takeLockedPicture("second", secondsAgo: 20)
            phone.device.setPositionServers(.unresponsive)
            // The page opens at once, and shows the aircraft as soon as the traffic is known.
            phone.openApp()
            try await phone.wait(2)
            #expect(phone.app.page == .photos)
            #expect(
                phone.app.photos.photos.map(\.preview)
                    == [.loaded(Data("small first".utf8)), .loaded(Data("small second".utf8))]
            )
            #expect(phone.app.photos.photos.allSatisfy { $0.candidates == nil })
            // The user leaves the app before that.
            phone.leaveApp()
            phone.device.setPositionServers(.normal)
            try await phone.wait(20)
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.photos.photos.count == 2)
            #expect(phone.app.photos.photos.allSatisfy { $0.candidates?.map(\.id) == [north] && $0.aircraft == nil })

            let photo = try #require(phone.app.photos.photos.last)
            try await phone.app.identify(try #require(photo.candidates?.first), on: photo.id)
            try await phone.wait(1)
            #expect(phone.app.isOnCard(try #require(phone.app.photos.photos.last)))
        }
    }

    @Test("from the Lock Screen show no aircraft if nobody knows any more what was there")
    func ignoresOldLockedPicture() throws {
        try phone.run { [phone] in
            try phone.takeLockedPicture(secondsAgo: 5000)
            phone.openApp()
            try await phone.wait(10)
            #expect(phone.app.page == nil)
            #expect(phone.lockedFolders.isEmpty)
            try phone.takeLockedPicture(secondsAgo: 500)
            try await phone.wait(1)
            #expect(phone.app.page == .photos)
            #expect(phone.app.photos.photos.last?.candidates?.isEmpty == true)
        }
    }
}
