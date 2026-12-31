import Foundation
import NearbyAircraftTestKit
import Testing

@testable import NearbyAircraftCore
@testable import NearbyAircraftPresentation

@Suite("Copies of the collection in iCloud", .onSimulatedPhone)
struct CollectionCopiesTests {
    private let cloud = SimulatedCloud()

    /// Returns a phone above which one aircraft circles, or none.
    private func phone(below type: ShortCode? = nil) throws -> SimulatedPhone {
        let aircraft = type.map { type in
            SimulatedAircraft(
                address: AircraftAddress(rawValue: 0xA00001),
                callsign: "UAL1",
                type: type,
                start: Coordinate(clampingLatitude: 37.8, longitude: -122.42),
                heading: 0,
                groundSpeed: 100,
                altitude: 10_000,
                turnRate: 3
            )
        }
        return try SimulatedPhone(sky: SimulatedSky(aircraft: aircraft.map { [$0] } ?? []), cloud: cloud)
    }

    /// Opens the app, lets the user see the aircraft above them, and leaves the app.
    private func collect(with phone: SimulatedPhone) throws {
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(10)
            await phone.app.addSighting(of: AircraftAddress(rawValue: 0xA00001))
            #expect(phone.app.page != nil)
            try await phone.expectOrderlyExit()
        }
    }

    @Test("bring it back when the user has deleted the app")
    func restoreCollection() throws {
        let old = try phone(below: "B744")
        try collect(with: old)
        let new = try phone()
        try new.run { [new, old] in
            try await new.wait(3600)
            new.openApp()
            var announcements: [Announcement] = []
            for _ in 0..<10 {
                try await new.wait(1)
                if let announcement = new.app.announcement { announcements.append(announcement) }
            }
            #expect(new.app.collectionEntry(for: "B744")?.state == .seen)
            #expect(try #require(new.app.collection).points == old.app.collection?.points)
            #expect(new.app.collection?.streak == 1)
            #expect(announcements.isEmpty, "The type is not new.")
            try await new.expectOrderlyExit()
        }
        #expect(cloud.collectionCopies(of: "robin").count == 1, "The one of the deleted app is not needed any more.")
        #expect(new.device.errors.value == [])
    }

    @Test("join what two iPhones have collected")
    func joinDevices() throws {
        let phones = (try phone(below: "B744"), try phone(below: "A388"))
        try collect(with: phones.0)
        try collect(with: phones.1)
        for phone in [phones.0, phones.1, phones.0] {
            try phone.run { [phone] in
                phone.openApp()
                try await phone.wait(10)
                for type in ["B744", "A388"] as [ShortCode] {
                    #expect(phone.app.collectionEntry(for: type)?.state == .seen)
                }
                try await phone.expectOrderlyExit()
            }
        }
        #expect(cloud.collectionCopies(of: "robin").count == 2)
    }

    @Test("also join two iPhones of which one was set up with the backup of the other")
    func joinRestoredDevice() throws {
        let old = try phone(below: "B744")
        try collect(with: old)
        let new = try phone(below: "A388")
        let folder = new.device.folder.url
        for name in try FileManager.default.contentsOfDirectory(atPath: old.device.folder.url.path) {
            try? FileManager.default.removeItem(at: folder.appending(path: name))
            try FileManager.default.copyItem(
                at: old.device.folder.url.appending(path: name),
                to: folder.appending(path: name)
            )
        }
        // The old one goes on after the backup.
        try collect(with: old)
        try collect(with: new)
        for _ in 0..<3 {
            for phone in [old, new] {
                try phone.run { [phone] in
                    phone.openApp()
                    try await phone.wait(10)
                    try await phone.expectOrderlyExit()
                }
            }
        }
        for phone in [old, new] {
            for type in ["B744", "A388"] as [ShortCode] { #expect(try state(of: type, on: phone) == .seen) }
        }
        #expect(cloud.collectionCopies(of: "robin").count == 2)
        // Each only writes when it knows something new, so it ends at some time.
        let revision = cloud.copyRevision.value
        for phone in [old, new] {
            try phone.run { [phone] in
                phone.openApp()
                try await phone.wait(10)
                try await phone.expectOrderlyExit()
            }
        }
        #expect(cloud.copyRevision.value == revision)
    }

    private func state(of type: ShortCode, on phone: SimulatedPhone) throws -> CardFace.State? {
        let state = Locked<CardFace.State?>(nil)
        try phone.run { [phone] in
            let current = phone.app.collectionEntry(for: type)?.state
            state.withLock { $0 = current }
        }
        return state.value
    }

    @Test("do not bring back what the user has not seen after all")
    func forgetSightings() throws {
        let phone = try phone(below: "B744")
        try collect(with: phone)
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            try await phone.app.removeSightings(of: "B744")
            try await phone.expectOrderlyExit()
        }
        try phone.killApp()
        for phone in [phone, try self.phone()] {
            try phone.run { [phone] in
                phone.openApp()
                try await phone.wait(5)
                #expect(phone.app.collectionEntry(for: "B744")?.state == .onRadar)
                try await phone.expectOrderlyExit()
            }
        }
    }

    @Test("are only written when something has changed")
    func areWrittenOnce() throws {
        let phone = try phone(below: "B744")
        try collect(with: phone)
        let revision = cloud.copyRevision.value
        try phone.run { [phone] in
            phone.openApp()
            try await phone.wait(5)
            try await phone.expectOrderlyExit()
        }
        #expect(cloud.copyRevision.value == revision)
    }

    @Test("remain if a newer version of the app has written them")
    func keepUnknownCopies() throws {
        cloud.setCollectionCopy(Data("new".utf8), named: "other", of: "robin")
        let phone = try phone(below: "B744")
        try collect(with: phone)
        #expect(cloud.collectionCopies(of: "robin")["other"] == Data("new".utf8))
        #expect(cloud.collectionCopies(of: "robin").count == 2)
        #expect(phone.device.errors.value == [])
    }
}
